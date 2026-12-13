param(
    [int]$Port = 18765
)

$ErrorActionPreference = 'Stop'
$appRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $appRoot
$pidFile = Join-Path $appRoot ("server-{0}.pid" -f $Port)
$logFile = Join-Path $appRoot ("server-{0}.log" -f $Port)
$startedAt = [DateTime]::UtcNow
$script:instanceId = [Guid]::NewGuid().ToString('N')
$script:serverPath = [IO.Path]::GetFullPath($MyInvocation.MyCommand.Path)
$script:processPath = ''
$selfProcess = $null
try {
    $selfProcess = Get-Process -Id $PID -ErrorAction Stop
    $script:processPath = [string]$selfProcess.Path
}
catch {
}
finally {
    if ($null -ne $selfProcess) {
        $selfProcess.Dispose()
    }
}

Import-Module (Join-Path $appRoot 'PortAtlas.Rules.psm1') -Force
Import-Module (Join-Path $appRoot 'PortAtlas.History.psm1') -Force
$script:platformKey = Get-PortAtlasPlatform
$configRoot = Join-Path $projectRoot 'config'
$historyPaths = PortAtlas.History\Get-PortAtlasHistoryPaths -ProjectRoot $projectRoot
$historyRoot = $historyPaths.Folder
$historyFile = $historyPaths.File
$portProfiles = Get-Content (Join-Path $configRoot 'port-profiles.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$signalRules = Get-Content (Join-Path $configRoot 'signal-rules.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:knownServices = Get-Content (Join-Path $configRoot 'known-services.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:appAliases = Get-Content (Join-Path $configRoot 'app-aliases.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:signalRules = $signalRules
$script:portNoteCache = @{}
$script:portProfile = Get-ConfigProperty -Object $portProfiles.profiles -Name $script:platformKey
if ($null -eq $script:portProfile) {
    $script:portProfile = $portProfiles.profiles.generic
}
$script:ruleProfile = Get-ConfigProperty -Object $signalRules.profiles -Name $script:platformKey
if ($null -eq $script:ruleProfile) {
    $script:ruleProfile = $signalRules.profiles.generic
}
$script:ruleDefaults = $signalRules.defaults
$script:observationThreshold = [string]$signalRules.defaultThreshold
$script:observationPolicies = @{}
foreach ($thresholdName in @('precision', 'balanced', 'recall')) {
    $script:observationPolicies[$thresholdName] = Get-ObservationPolicy `
        -Thresholds $signalRules.thresholds `
        -Name $thresholdName
}
if (-not $script:observationPolicies.ContainsKey($script:observationThreshold)) {
    $script:observationThreshold = 'balanced'
}
$script:recallObservationPolicy = $script:observationPolicies.recall
$script:systemProcessSet = [System.Collections.Generic.HashSet[string]]::new(
    [StringComparer]::OrdinalIgnoreCase
)
foreach ($systemProcessName in @($script:ruleProfile.systemProcesses)) {
    [void]$script:systemProcessSet.Add(([string]$systemProcessName).Trim())
}

function Get-RuleDefault {
    param(
        [string]$Name,
        [object]$Fallback
    )

    $property = $script:ruleDefaults.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return $Fallback
    }
    return $property.Value
}

$script:listenerPersistenceSeconds = [Math]::Max(
    0.25,
    [double](Get-RuleDefault -Name 'listenerPersistenceSeconds' -Fallback 2)
)
$script:listenerCooldownMinutes = [Math]::Max(
    0,
    [double](Get-RuleDefault -Name 'listenerCooldownMinutes' -Fallback 5)
)
$script:surgeMinimumSamples = [Math]::Max(
    1,
    [int](Get-RuleDefault -Name 'surgeMinimumSamples' -Fallback 16)
)
$script:surgeHistorySamples = [Math]::Max(
    1,
    [int](Get-RuleDefault -Name 'surgeHistorySamples' -Fallback 12)
)
$script:surgeMinimumMedian = [double](Get-RuleDefault -Name 'surgeMinimumMedian' -Fallback 5)
$script:surgeMinimumEndpoints = [int](Get-RuleDefault -Name 'surgeMinimumEndpoints' -Fallback 80)
$script:surgeHighEndpoints = [int](Get-RuleDefault -Name 'surgeHighEndpoints' -Fallback 500)
$script:surgeCooldownMinutes = [Math]::Max(
    0,
    [double](Get-RuleDefault -Name 'surgeCooldownMinutes' -Fallback 3)
)

$script:collectorName = switch ($script:platformKey) {
    'windows' { 'netstat' }
    'linux' { 'ss' }
    'macos' { 'lsof' }
    default { 'unsupported' }
}

function Write-AppLog {
    param([string]$Message)

    try {
        if (Test-Path -LiteralPath $logFile) {
            $logItem = Get-Item -LiteralPath $logFile
            if ($logItem.Length -gt 1MB) {
                Move-Item -LiteralPath $logFile -Destination ($logFile + '.1') -Force
            }
        }
        Add-Content -LiteralPath $logFile -Value (
            '[{0:yyyy-MM-dd HH:mm:ss}] {1}' -f (Get-Date), $Message
        ) -Encoding UTF8
    }
    catch {
    }
}

$script:staticAssets = @{}
function Get-StaticAssetBytes {
    param(
        [string]$FileName,
        [string]$ContentType
    )

    if (-not $script:staticAssets.ContainsKey($FileName)) {
        $content = Get-Content -LiteralPath (Join-Path $appRoot $FileName) -Raw -Encoding UTF8
        $script:staticAssets[$FileName] = @{
            ContentType = $ContentType
            Body = [System.Text.Encoding]::UTF8.GetBytes($content)
        }
    }
    return $script:staticAssets[$FileName]
}

$script:nativePortReaderAvailable = $false
if ($script:platformKey -eq 'windows') {
try {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Net;
using System.Runtime.InteropServices;

namespace PortAtlasNative
{
    [StructLayout(LayoutKind.Sequential)]
    public sealed class NativePortConnection
    {
        public string Protocol;
        public string LocalAddress;
        public int LocalPort;
        public string RemoteAddress;
        public int RemotePort;
        public string State;
        public int ProcessId;
        public string ProcessNameHint = "";
        public int BucketId = 0;
        public int Port
        {
            get { return LocalPort; }
        }
    }

    public static class NativePortReader
    {
        private const int AF_INET = 2;
        private const int AF_INET6 = 23;
        private const int TCP_TABLE_OWNER_PID_ALL = 5;
        private const int UDP_TABLE_OWNER_PID = 1;
        private const uint ERROR_INSUFFICIENT_BUFFER = 122;

        [StructLayout(LayoutKind.Sequential)]
        private struct MibTcp4Row
        {
            public uint State;
            public uint LocalAddress;
            public uint LocalPort;
            public uint RemoteAddress;
            public uint RemotePort;
            public uint ProcessId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MibTcp6Row
        {
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)]
            public byte[] LocalAddress;
            public uint LocalScopeId;
            public uint LocalPort;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)]
            public byte[] RemoteAddress;
            public uint RemoteScopeId;
            public uint RemotePort;
            public uint State;
            public uint ProcessId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MibUdp4Row
        {
            public uint LocalAddress;
            public uint LocalPort;
            public uint ProcessId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MibUdp6Row
        {
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)]
            public byte[] LocalAddress;
            public uint LocalScopeId;
            public uint LocalPort;
            public uint ProcessId;
        }

        [DllImport("iphlpapi.dll", SetLastError = true)]
        private static extern uint GetExtendedTcpTable(
            IntPtr table,
            ref int size,
            bool order,
            int addressFamily,
            int tableClass,
            uint reserved
        );

        [DllImport("iphlpapi.dll", SetLastError = true)]
        private static extern uint GetExtendedUdpTable(
            IntPtr table,
            ref int size,
            bool order,
            int addressFamily,
            int tableClass,
            uint reserved
        );

        private static string Ip4(uint address)
        {
            byte[] bytes = BitConverter.GetBytes(address);
            return new IPAddress(bytes).ToString();
        }

        private static int HostPort(uint port)
        {
            return ((int)(port & 0xFF) << 8) | (int)((port >> 8) & 0xFF);
        }

        private static string TcpState(uint state)
        {
            switch (state)
            {
                case 1: return "CLOSED";
                case 2: return "LISTENING";
                case 3: return "SYN_SENT";
                case 4: return "SYN_RECEIVED";
                case 5: return "ESTABLISHED";
                case 6: return "FIN_WAIT1";
                case 7: return "FIN_WAIT2";
                case 8: return "CLOSE_WAIT";
                case 9: return "CLOSING";
                case 10: return "LAST_ACK";
                case 11: return "TIME_WAIT";
                case 12: return "DELETE_TCB";
                default: return "STATE_" + state;
            }
        }

        private static IntPtr ReadTcpTable(int addressFamily, int tableClass, out int count)
        {
            int size = 0;
            uint result = GetExtendedTcpTable(IntPtr.Zero, ref size, false, addressFamily, tableClass, 0);
            if (result != ERROR_INSUFFICIENT_BUFFER && result != 0)
            {
                throw new Win32Exception((int)result);
            }

            IntPtr buffer = Marshal.AllocHGlobal(size);
            result = GetExtendedTcpTable(buffer, ref size, false, addressFamily, tableClass, 0);
            if (result != 0)
            {
                Marshal.FreeHGlobal(buffer);
                throw new Win32Exception((int)result);
            }

            count = Marshal.ReadInt32(buffer);
            return buffer;
        }

        private static IntPtr ReadUdpTable(int addressFamily, int tableClass, out int count)
        {
            int size = 0;
            uint result = GetExtendedUdpTable(IntPtr.Zero, ref size, false, addressFamily, tableClass, 0);
            if (result != ERROR_INSUFFICIENT_BUFFER && result != 0)
            {
                throw new Win32Exception((int)result);
            }

            IntPtr buffer = Marshal.AllocHGlobal(size);
            result = GetExtendedUdpTable(buffer, ref size, false, addressFamily, tableClass, 0);
            if (result != 0)
            {
                Marshal.FreeHGlobal(buffer);
                throw new Win32Exception((int)result);
            }

            count = Marshal.ReadInt32(buffer);
            return buffer;
        }

        public static NativePortConnection[] Read()
        {
            List<NativePortConnection> rows = new List<NativePortConnection>();
            ReadTcp(rows, AF_INET);
            ReadTcp(rows, AF_INET6);
            ReadUdp(rows, AF_INET);
            ReadUdp(rows, AF_INET6);
            return rows.ToArray();
        }

        private static void ReadTcp(List<NativePortConnection> rows, int addressFamily)
        {
            int count;
            IntPtr buffer = ReadTcpTable(addressFamily, TCP_TABLE_OWNER_PID_ALL, out count);
            try
            {
                Type rowType = addressFamily == AF_INET ? typeof(MibTcp4Row) : typeof(MibTcp6Row);
                int rowSize = Marshal.SizeOf(rowType);
                long rowStart = buffer.ToInt64() + 4;

                for (int index = 0; index < count; index++)
                {
                    IntPtr rowPointer = new IntPtr(rowStart + index * rowSize);
                    if (addressFamily == AF_INET)
                    {
                        MibTcp4Row row = (MibTcp4Row)Marshal.PtrToStructure(rowPointer, typeof(MibTcp4Row));
                        rows.Add(new NativePortConnection
                        {
                            Protocol = "TCP",
                            LocalAddress = Ip4(row.LocalAddress),
                            LocalPort = HostPort(row.LocalPort),
                            RemoteAddress = Ip4(row.RemoteAddress),
                            RemotePort = HostPort(row.RemotePort),
                            State = TcpState(row.State),
                            ProcessId = (int)row.ProcessId
                        });
                    }
                    else
                    {
                        MibTcp6Row row = (MibTcp6Row)Marshal.PtrToStructure(rowPointer, typeof(MibTcp6Row));
                        rows.Add(new NativePortConnection
                        {
                            Protocol = "TCP",
                            LocalAddress = new IPAddress(row.LocalAddress, row.LocalScopeId).ToString(),
                            LocalPort = HostPort(row.LocalPort),
                            RemoteAddress = new IPAddress(row.RemoteAddress, row.RemoteScopeId).ToString(),
                            RemotePort = HostPort(row.RemotePort),
                            State = TcpState(row.State),
                            ProcessId = (int)row.ProcessId
                        });
                    }
                }
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
            }
        }

        private static void ReadUdp(List<NativePortConnection> rows, int addressFamily)
        {
            int count;
            IntPtr buffer = ReadUdpTable(addressFamily, UDP_TABLE_OWNER_PID, out count);
            try
            {
                Type rowType = addressFamily == AF_INET ? typeof(MibUdp4Row) : typeof(MibUdp6Row);
                int rowSize = Marshal.SizeOf(rowType);
                long rowStart = buffer.ToInt64() + 4;

                for (int index = 0; index < count; index++)
                {
                    IntPtr rowPointer = new IntPtr(rowStart + index * rowSize);
                    if (addressFamily == AF_INET)
                    {
                        MibUdp4Row row = (MibUdp4Row)Marshal.PtrToStructure(rowPointer, typeof(MibUdp4Row));
                        rows.Add(new NativePortConnection
                        {
                            Protocol = "UDP",
                            LocalAddress = Ip4(row.LocalAddress),
                            LocalPort = HostPort(row.LocalPort),
                            RemoteAddress = "0.0.0.0",
                            RemotePort = 0,
                            State = "OPEN",
                            ProcessId = (int)row.ProcessId
                        });
                    }
                    else
                    {
                        MibUdp6Row row = (MibUdp6Row)Marshal.PtrToStructure(rowPointer, typeof(MibUdp6Row));
                        rows.Add(new NativePortConnection
                        {
                            Protocol = "UDP",
                            LocalAddress = new IPAddress(row.LocalAddress, row.LocalScopeId).ToString(),
                            LocalPort = HostPort(row.LocalPort),
                            RemoteAddress = "::",
                            RemotePort = 0,
                            State = "OPEN",
                            ProcessId = (int)row.ProcessId
                        });
                    }
                }
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
            }
        }
    }
}
'@ -ErrorAction Stop
    $script:nativePortReaderAvailable = $true
}
catch {
    Write-AppLog ("native port reader unavailable: " + $_.Exception.Message)
}
}
if ($script:nativePortReaderAvailable) {
    $script:collectorName = 'iphlpapi'
}

$script:hasConnectionBaseline = $false
$script:lastConnectionKeys = $null
$script:hasListenerBaseline = $false
$script:previousListenerKeys = $null
$script:observationStartedAt = [DateTime]::UtcNow
$script:events = New-Object System.Collections.Generic.List[object]
$script:alerts = New-Object System.Collections.Generic.List[object]
$script:processInfoCache = @{}
$script:processCacheRequests = 0
$script:processCacheTtlSamples = 24
$script:processNegativeCacheTtlSamples = 6
$script:snapshotRequestCount = 0
$script:maintenanceIntervalRequests = 32
$script:maintenanceIntervalSeconds = 20
$script:lastMaintenanceAt = [DateTime]::UtcNow
$script:applicationHistory = $null
$script:historyFeatureEnabled = $true
$script:historyDirty = $false
$script:historyLastSavedAt = [DateTime]::MinValue
$script:historyFilePresentAtLastCheck = $false
$script:listenerNoveltyEvents = New-Object System.Collections.Generic.List[object]
$script:shutdownRequested = $false
$script:lastBucketSource = $null
$script:bucketHistories = @{}
$script:lastBucketAlerts = @{}
$script:lastListenerAlerts = @{}
$script:pendingListeners = @{}
$script:lastSignalSignatures = @{}
$script:sampleCount = 0
$script:cachedSnapshotBody = $null
$script:cachedSnapshotAt = [DateTime]::MinValue
$script:snapshotReuseMilliseconds = 2000
$script:bucketDefinitions = @(
    $script:portProfile.ranges |
        Sort-Object { [int]$_.start } |
        ForEach-Object {
            [pscustomobject]@{
                Id = [int]$_.id
                Start = [int]$_.start
                End = [int]$_.end
                Label = [string]$_.label
            }
        }
)
$script:bucketCount = $script:bucketDefinitions.Count
$script:bucketForPort = [int[]]::new(65536)
foreach ($definition in $script:bucketDefinitions) {
    for ($bucketPort = $definition.Start; $bucketPort -le $definition.End; $bucketPort++) {
        $script:bucketForPort[$bucketPort] = $definition.Id
    }
}

function Get-BucketDefinition {
    param([int]$PortNumber)

    if ($PortNumber -ge 0 -and $PortNumber -le 65535) {
        $bucketId = $script:bucketForPort[$PortNumber]
        return $script:bucketDefinitions[$bucketId - 1]
    }
    return $script:bucketDefinitions[$script:bucketDefinitions.Count - 1]
}



function Get-NetstatConnections {
    if ($script:platformKey -eq 'windows' -and $script:nativePortReaderAvailable) {
        try {
            $nativeRows = [PortAtlasNative.NativePortReader]::Read()
            $rows = New-Object System.Collections.Generic.List[object]
            foreach ($nativeRow in $nativeRows) {
                if ($nativeRow.LocalPort -ge 0 -and $nativeRow.LocalPort -le 65535) {
                    $rows.Add($nativeRow)
                }
            }
            return $rows.ToArray()
        }
        catch {
            Write-AppLog ("native port read failed; falling back to netstat: " + $_.Exception.Message)
        }
    }

    switch ($script:platformKey) {
        'windows' {
            return Get-NetstatConnectionsFallback
        }
        'linux' {
            return Get-SsConnections
        }
        'macos' {
            return Get-LsofConnections
        }
        default {
            return @()
        }
    }
}

function Get-NetstatConnectionsFallback {
    try {
        $systemDirectory = [Environment]::GetFolderPath([Environment+SpecialFolder]::System)
        $netstatPath = Join-Path $systemDirectory 'netstat.exe'
        if (-not (Test-Path -LiteralPath $netstatPath -PathType Leaf)) {
            throw 'netstat.exe was not found in the Windows system directory.'
        }
        $rawLines = @(& $netstatPath -ano -p tcp 2>$null)
        $rawLines += @(& $netstatPath -ano -p udp 2>$null)
    }
    catch {
        Write-AppLog ("netstat failed: " + $_.Exception.Message)
        return @()
    }

    return Add-ConnectionMetadata -Rows (Convert-NetstatOutput -Lines $rawLines)
}

function Get-SsConnections {
    try {
        $rawLines = @(& ss -H -tuanp 2>$null)
        return Add-ConnectionMetadata -Rows (Convert-SsOutput -Lines $rawLines)
    }
    catch {
        Write-AppLog ("ss failed: " + $_.Exception.Message)
        return @()
    }
}

function Get-LsofConnections {
    try {
        $rawLines = @(& lsof -nP -iTCP -iUDP -FpcPnT 2>$null)
        return Add-ConnectionMetadata -Rows (Convert-LsofOutput -Lines $rawLines)
    }
    catch {
        Write-AppLog ("lsof failed: " + $_.Exception.Message)
        return @()
    }
}

function Add-ConnectionMetadata {
    param([object[]]$Rows)

    $result = New-Object System.Collections.Generic.List[object]
    foreach ($row in $Rows) {
        $hint = ''
        if ($null -ne $row.PSObject.Properties['ProcessNameHint']) {
            $hint = [string]$row.ProcessNameHint
        }
        $result.Add([pscustomobject]@{
            Protocol = $row.Protocol
            LocalAddress = $row.LocalAddress
            Port = [int]$row.Port
            RemoteAddress = $row.RemoteAddress
            RemotePort = [int]$row.RemotePort
            State = $row.State
            ProcessId = [int]$row.ProcessId
            ProcessNameHint = $hint
            BucketId = 0
        })
    }
    return $result.ToArray()
}



function Get-FriendlyApplicationName {
    param(
        [string]$ProcessName,
        [string]$Description,
        [string]$ProductName
    )

    return PortAtlas.Rules\Get-FriendlyApplicationName `
        -ProcessName $ProcessName `
        -Description $Description `
        -ProductName $ProductName `
        -Aliases $script:appAliases
}

function Resolve-ProcessInfo {
    param(
        [int]$ProcessId,
        [string]$ProcessNameHint = ''
    )

    $cacheKey = $ProcessId
    if ($script:processInfoCache.ContainsKey($cacheKey)) {
        $cached = $script:processInfoCache[$cacheKey]
        $hintMatches = (
            [string]::IsNullOrWhiteSpace($ProcessNameHint) -or
            $cached.ProcessNameHint -eq $ProcessNameHint
        )
        if ($cached.ExpiresAfterSample -gt $script:sampleCount -and $hintMatches) {
            return $cached.Info
        }
        $script:processInfoCache.Remove($cacheKey)
    }

    if ($ProcessId -eq 0) {
        $systemInfo = [pscustomobject]@{
            ProcessId = 0
            ProcessName = 'System'
            Application = '系统网络栈'
            IdentitySource = 'alias'
            IdentityConfidence = 'high'
            NormalizedProcessName = 'system'
            ProductName = ''
            FileDescription = ''
            CompanyName = ''
            ExecutablePath = ''
            HistoryApplicationKey = "$($script:platformKey)|system|nopath"
        }
        $script:processInfoCache[$cacheKey] = @{
            Info = $systemInfo
            ExpiresAfterSample = $script:sampleCount + $script:processCacheTtlSamples
            ProcessNameHint = ''
        }
        return $systemInfo
    }
    if ($ProcessId -eq $PID) {
        $serverInfo = [pscustomobject]@{
            ProcessId = $ProcessId
            ProcessName = 'PowerShell'
            Application = 'Port Atlas 本地服务'
            IdentitySource = 'alias'
            IdentityConfidence = 'high'
            NormalizedProcessName = 'port-atlas'
            ProductName = 'Port Atlas'
            FileDescription = 'Local port monitoring service'
            CompanyName = ''
            ExecutablePath = $script:serverPath
            HistoryApplicationKey = PortAtlas.History\Get-ApplicationHistoryKey `
                -PlatformName $script:platformKey `
                -ProcessInfo ([pscustomobject]@{
                    NormalizedProcessName = 'port-atlas'
                    ProcessName = 'PowerShell'
                    ExecutablePath = $script:serverPath
                })
        }
        $script:processInfoCache[$cacheKey] = @{
            Info = $serverInfo
            ExpiresAfterSample = $script:sampleCount + $script:processCacheTtlSamples
            ProcessNameHint = ''
        }
        return $serverInfo
    }

    $processName = if (-not [string]::IsNullOrWhiteSpace($ProcessNameHint)) {
        $ProcessNameHint
    }
    else {
        "PID $ProcessId"
    }
    $applicationName = '未知应用'
    $description = ''
    $productName = ''
    $companyName = ''
    $executablePath = ''
    $processFound = $false
    $process = $null
    try {
        $process = [System.Diagnostics.Process]::GetProcessById($ProcessId)
        $processFound = $true
        $processName = $process.ProcessName
        try {
            $description = $process.Description
            $productName = $process.Product
            $companyName = $process.Company
        }
        catch {
        }
        try {
            $executablePath = [string]$process.MainModule.FileName
        }
        catch {
        }
    }
    catch {
    }
    finally {
        if ($null -ne $process) {
            $process.Dispose()
        }
    }

    $identity = PortAtlas.Rules\Resolve-ApplicationIdentity `
        -ProcessName $processName `
        -Description $description `
        -ProductName $productName `
        -CompanyName $companyName `
        -Aliases $script:appAliases
    $applicationName = $identity.Name
    $info = [pscustomobject]@{
        ProcessId = $ProcessId
        ProcessName = $processName
        Application = $applicationName
        IdentitySource = $identity.Source
        IdentityConfidence = $identity.Confidence
        NormalizedProcessName = $identity.NormalizedProcessName
        ProductName = $productName
        FileDescription = $description
        CompanyName = $companyName
        ExecutablePath = $executablePath
        HistoryApplicationKey = ''
    }
    $info.HistoryApplicationKey = PortAtlas.History\Get-ApplicationHistoryKey `
        -PlatformName $script:platformKey `
        -ProcessInfo $info
    $ttlSamples = if ($processFound) {
        $script:processCacheTtlSamples
    }
    else {
        $script:processNegativeCacheTtlSamples
    }
    $script:processInfoCache[$cacheKey] = @{
        Info = $info
        ExpiresAfterSample = $script:sampleCount + $ttlSamples
        ProcessNameHint = $(if ([string]::IsNullOrWhiteSpace($ProcessNameHint)) { '' } else { $ProcessNameHint })
    }

    $script:processCacheRequests++
    if ($script:processCacheRequests % 64 -eq 0) {
        foreach ($entryKey in @($script:processInfoCache.Keys)) {
            if ($script:processInfoCache[$entryKey].ExpiresAfterSample -le $script:sampleCount) {
                $script:processInfoCache.Remove($entryKey)
            }
        }
        if ($script:processInfoCache.Count -gt 512) {
            @($script:processInfoCache.Keys) |
                Select-Object -First 128 |
                ForEach-Object { $script:processInfoCache.Remove($_) }
        }
    }
    return $info
}

function Save-ApplicationHistory {
    if ($null -eq $script:applicationHistory) {
        return
    }
    try {
        PortAtlas.History\Write-PortAtlasHistory `
            -History $script:applicationHistory `
            -Path $historyFile
        $script:historyDirty = $false
        $script:historyLastSavedAt = [DateTime]::UtcNow
        $script:historyFilePresentAtLastCheck = $true
    }
    catch {
        Write-AppLog ("port history save failed: " + $_.Exception.Message)
    }
}

function Initialize-ApplicationHistory {
    try {
        $script:applicationHistory = PortAtlas.History\Read-PortAtlasHistory `
            -Path $historyFile `
            -DefaultEnabled $true
    }
    catch {
        Write-AppLog ("port history load failed; rebuilding empty history: " + $_.Exception.Message)
        $script:applicationHistory = PortAtlas.History\New-PortAtlasHistory -Enabled $true
    }
    $script:historyFeatureEnabled = [bool]$script:applicationHistory.enabled
    if (-not (Test-Path -LiteralPath $historyFile -PathType Leaf)) {
        Save-ApplicationHistory
    }
    else {
        $script:historyFilePresentAtLastCheck = $true
    }
}

function Ensure-ApplicationHistoryFile {
    if (-not $script:historyFeatureEnabled) {
        return
    }
    if (
        $script:historyFilePresentAtLastCheck -and
        -not (Test-Path -LiteralPath $historyFile -PathType Leaf)
    ) {
        $script:applicationHistory = PortAtlas.History\New-PortAtlasHistory -Enabled $true
        $script:historyDirty = $true
        Save-ApplicationHistory
    }
}

function Set-ApplicationHistoryEnabled {
    param([bool]$Enabled)

    if ($Enabled) {
        $script:applicationHistory = PortAtlas.History\New-PortAtlasHistory -Enabled $true
        $script:historyFeatureEnabled = $true
        $script:historyDirty = $true
        $script:listenerNoveltyEvents.Clear()
        Save-ApplicationHistory
        $script:cachedSnapshotBody = $null
        return
    }

    $script:historyFeatureEnabled = $false
    $script:applicationHistory.enabled = $false
    $script:historyDirty = $true
    $script:listenerNoveltyEvents.Clear()
    Save-ApplicationHistory
    $script:cachedSnapshotBody = $null
}

function Reset-ApplicationHistory {
    $script:applicationHistory = PortAtlas.History\New-PortAtlasHistory `
        -Enabled $script:historyFeatureEnabled
    $script:historyDirty = $true
    $script:listenerNoveltyEvents.Clear()
    Save-ApplicationHistory
    $script:cachedSnapshotBody = $null
}

function Get-ListenerHistoryContext {
    param(
        [object]$ProcessInfo,
        [object]$Listener
    )

    if (-not $script:historyFeatureEnabled -or $null -eq $script:applicationHistory) {
        return PortAtlas.History\Get-ApplicationPortHistoryContext `
            -History $null `
            -ApplicationKey '' `
            -PortNumber $Listener.Port `
            -Protocol $Listener.Protocol
    }
    $applicationKey = [string]$ProcessInfo.HistoryApplicationKey
    if ([string]::IsNullOrWhiteSpace($applicationKey)) {
        $applicationKey = PortAtlas.History\Get-ApplicationHistoryKey `
            -PlatformName $script:platformKey `
            -ProcessInfo $ProcessInfo
    }
    $context = PortAtlas.History\Get-ApplicationPortHistoryContext `
        -History $script:applicationHistory `
        -ApplicationKey $applicationKey `
        -PortNumber $Listener.Port `
        -Protocol $Listener.Protocol
    $context | Add-Member -NotePropertyName ApplicationKey -NotePropertyValue $applicationKey -Force
    $context | Add-Member -NotePropertyName RecentListenerPortCount -NotePropertyValue @(
        $script:listenerNoveltyEvents |
            Where-Object { $_.ApplicationKey -eq $applicationKey } |
            Measure-Object | Select-Object -ExpandProperty Count
    ) -Force
    return $context
}

function Update-ApplicationHistory {
    param(
        [object[]]$Listeners,
        [hashtable]$ProcessInfoByPid
    )

    if (-not $script:historyFeatureEnabled -or $null -eq $script:applicationHistory) {
        return
    }
    $saveIntervalSeconds = [Math]::Max(
        1,
        [int](Get-ConfigProperty `
            -Object $script:signalRules.history `
            -Name 'saveIntervalSeconds' `
            -Fallback 10)
    )
    $maxApplications = [Math]::Max(
        1,
        [int](Get-ConfigProperty `
            -Object $script:signalRules.history `
            -Name 'maxApplications' `
            -Fallback 500)
    )
    $maxPortsPerApplication = [Math]::Max(
        1,
        [int](Get-ConfigProperty `
            -Object $script:signalRules.history `
            -Name 'maxPortsPerApplication' `
            -Fallback 256)
    )
    $significantChange = $false
    foreach ($listener in $Listeners) {
        $processInfo = $ProcessInfoByPid[[int]$listener.ProcessId]
        if ($null -eq $processInfo) {
            continue
        }
        $applicationKey = [string]$processInfo.HistoryApplicationKey
        if ([string]::IsNullOrWhiteSpace($applicationKey)) {
            $applicationKey = PortAtlas.History\Get-ApplicationHistoryKey `
                -PlatformName $script:platformKey `
                -ProcessInfo $processInfo
        }
        if (PortAtlas.History\Add-ApplicationPortObservation `
            -History $script:applicationHistory `
            -ApplicationKey $applicationKey `
            -ProcessInfo $processInfo `
            -Listener $listener `
            -MaxApplications $maxApplications `
            -MaxPortsPerApplication $maxPortsPerApplication
        ) {
            $significantChange = $true
        }
    }
    $script:historyDirty = $true
    if (
        $significantChange -or
        ([DateTime]::UtcNow - $script:historyLastSavedAt).TotalSeconds -ge $saveIntervalSeconds
    ) {
        Save-ApplicationHistory
    }
}



function Get-PortNote {
    param([int]$PortNumber)
    $cacheKey = [string]$PortNumber
    if ($script:portNoteCache.ContainsKey($cacheKey)) {
        return $script:portNoteCache[$cacheKey]
    }
    $note = PortAtlas.Rules\Get-PortNote `
        -PortNumber $PortNumber `
        -KnownServices $script:knownServices
    $script:portNoteCache[$cacheKey] = $note
    return $note
}

function Get-BucketPortDetails {
    param([int]$BucketId)

    if (
        $null -eq $script:lastBucketSource -or
        -not $script:lastBucketSource.BucketLookup.ContainsKey($BucketId)
    ) {
        return @()
    }
    $source = $script:lastBucketSource
    $bucket = $source.BucketLookup[$BucketId]
    $portEntries = [object[]]@($bucket.PortGroups.Values)
    for ($portIndex = 1; $portIndex -lt $portEntries.Count; $portIndex++) {
        $currentEntry = $portEntries[$portIndex]
        $currentPort = [int]$currentEntry.Port
        $insertIndex = $portIndex - 1
        while (
            $insertIndex -ge 0 -and
            [int]$portEntries[$insertIndex].Port -gt $currentPort
        ) {
            $portEntries[$insertIndex + 1] = $portEntries[$insertIndex]
            $insertIndex--
        }
        $portEntries[$insertIndex + 1] = $currentEntry
    }

    $ports = [object[]]::new($portEntries.Count)
    for ($portIndex = 0; $portIndex -lt $portEntries.Count; $portIndex++) {
        $portEntry = $portEntries[$portIndex]
        $processInfos = New-Object System.Collections.Generic.List[object]
        $applicationSet = [System.Collections.Generic.HashSet[string]]::new(
            [StringComparer]::Ordinal
        )
        foreach ($processId in $portEntry.ProcessIds) {
            if ($processInfos.Count -ge 8) {
                break
            }
            $processInfo = $source.ProcessInfoByPid[[int]$processId]
            if ($null -eq $processInfo) {
                continue
            }
            $processInfos.Add($processInfo)
            if (-not [string]::IsNullOrWhiteSpace([string]$processInfo.Application)) {
                [void]$applicationSet.Add([string]$processInfo.Application)
            }
        }

        $protocolArray = [string[]]@($portEntry.Protocols)
        [Array]::Sort($protocolArray)
        $stateKeys = [string[]]@($portEntry.States.Keys)
        [Array]::Sort($stateKeys)
        $stateParts = [string[]]::new($stateKeys.Count)
        for ($stateIndex = 0; $stateIndex -lt $stateKeys.Count; $stateIndex++) {
            $stateKey = $stateKeys[$stateIndex]
            $stateParts[$stateIndex] = '{0} {1}' -f $stateKey, $portEntry.States[$stateKey]
        }
        $portKey = [string]$portEntry.Port
        $ports[$portIndex] = [pscustomobject]@{
            Port = $portEntry.Port
            Protocols = $protocolArray -join ' / '
            Count = $portEntry.Count
            States = $stateParts -join ' · '
            Applications = @($applicationSet)
            ProcessDetails = $processInfos.ToArray()
            New60 = $(if ($source.EventsByPort.ContainsKey($portKey)) {
                $source.EventsByPort[$portKey]
            } else {
                0
            })
            Note = Get-PortNote -PortNumber $portEntry.Port
        }
    }
    return $ports
}

function Test-DashboardTraffic {
    param([object]$Connection)

    return ($Connection.Port -eq $Port -or $Connection.RemotePort -eq $Port)
}



function Test-SystemProcessName {
    param([string]$ProcessName)
    if ([string]::IsNullOrWhiteSpace($ProcessName)) {
        return $false
    }
    return $script:systemProcessSet.Contains($ProcessName.Trim())
}



function Get-ListenerAssessment {
    param(
        [object]$Listener,
        [object]$HistoryContext = $null
    )

    $processInfo = Resolve-ProcessInfo -ProcessId $Listener.ProcessId -ProcessNameHint $Listener.ProcessNameHint
    return PortAtlas.Rules\Get-ListenerAssessment `
        -Listener $Listener `
        -ProcessInfo $processInfo `
        -RuleProfile $script:ruleProfile `
        -Defaults $script:ruleDefaults `
        -KnownServices $script:knownServices `
        -SignalRules $script:signalRules `
        -ObservationPolicy $script:recallObservationPolicy `
        -HistoryContext $HistoryContext
}

function Add-Alert {
    param(
        [string]$Time,
        [string]$Severity,
        [string]$Title,
        [string]$Detail,
        [int]$BucketId,
        [int]$PortNumber,
        [string]$Protocol,
        [int]$ProcessId,
        [string]$Application = '',
        [string]$ProcessName = '',
        [string]$LocalAddress = '',
        [string]$RemoteAddress = '',
        [int]$RemotePort = 0,
        [string]$State = '',
        [string[]]$RiskFactors = @(),
        [string[]]$RiskCodes = @(),
        [string]$Rule = '',
        [string]$RuleCode = '',
        [string]$Kind = '',
        [int]$Score = 0,
        [string]$IdentitySource = '',
        [string]$IdentityConfidence = ''
    )

    $script:alerts.Add([pscustomobject]@{
        Id = [Guid]::NewGuid().ToString('N')
        Time = $Time
        Severity = $Severity
        Title = $Title
        Detail = $Detail
        BucketId = $BucketId
        Port = $PortNumber
        Protocol = $Protocol
        ProcessId = $ProcessId
        Application = $Application
        ProcessName = $ProcessName
        LocalAddress = $LocalAddress
        RemoteAddress = $RemoteAddress
        RemotePort = $RemotePort
        State = $State
        RiskFactors = @($RiskFactors)
        RiskCodes = @($RiskCodes)
        Rule = $Rule
        RuleCode = $RuleCode
        Kind = $Kind
        Score = $Score
        IdentitySource = $IdentitySource
        IdentityConfidence = $IdentityConfidence
    })
}

function Get-Median {
    param([object[]]$Values)

    if ($null -eq $Values -or $Values.Count -eq 0) {
        return 0
    }

    $sorted = [double[]]::new($Values.Count)
    for ($valueIndex = 0; $valueIndex -lt $Values.Count; $valueIndex++) {
        $sorted[$valueIndex] = [double]$Values[$valueIndex]
    }
    [Array]::Sort($sorted)
    $middle = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) {
        return [double]$sorted[$middle]
    }

    return ([double]$sorted[$middle - 1] + [double]$sorted[$middle]) / 2
}

function Get-Snapshot {
    $sampleWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $stageWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $now = [DateTime]::UtcNow
    $nowIso = $now.ToString('o')
    $script:sampleCount++
    Ensure-ApplicationHistoryFile
    $historyRetentionMinutes = [Math]::Max(
        1,
        [double](Get-ConfigProperty `
            -Object $script:signalRules.history `
            -Name 'retentionMinutes' `
            -Fallback 5)
    )
    while (
        $script:listenerNoveltyEvents.Count -gt 0 -and
        $script:listenerNoveltyEvents[0].Time -lt $now.AddMinutes(-$historyRetentionMinutes)
    ) {
        $script:listenerNoveltyEvents.RemoveAt(0)
    }

    $connections = @(Get-NetstatConnections)
    $collectMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Restart()
    $processInfoByPid = @{}
    $currentConnectionKeys = [System.Collections.Generic.HashSet[string]]::new()
    $currentListenerKeys = [System.Collections.Generic.HashSet[string]]::new()
    $currentListenerMap = @{}
    $currentListeners = New-Object System.Collections.Generic.List[object]
    foreach ($connection in $connections) {
        $processKey = [int]$connection.ProcessId
        $hasUsefulHint = -not [string]::IsNullOrWhiteSpace([string]$connection.ProcessNameHint)
        if (
            -not $processInfoByPid.ContainsKey($processKey) -or
            (
                $hasUsefulHint -and
                $processInfoByPid[$processKey].Application -eq '未知应用'
            )
        ) {
            $processInfoByPid[$processKey] = Resolve-ProcessInfo `
                -ProcessId $connection.ProcessId `
                -ProcessNameHint $connection.ProcessNameHint
        }
        $connection.BucketId = $script:bucketForPort[[int]$connection.Port]
        $key = '{0}|{1}|{2}|{3}|{4}|{5}' -f (
            $connection.Protocol,
            $connection.LocalAddress,
            $connection.Port,
            $connection.RemoteAddress,
            $connection.RemotePort,
            $connection.ProcessId
        )
        if ($currentConnectionKeys.Add($key)) {
            if (
                $script:hasConnectionBaseline -and
                -not $script:lastConnectionKeys.Contains($key)
            ) {
                if (-not (Test-DashboardTraffic -Connection $connection)) {
                    $script:events.Add([pscustomobject]@{
                        Time = $now
                        BucketId = 0
                        Protocol = $connection.Protocol
                        LocalAddress = $connection.LocalAddress
                        Port = $connection.Port
                        RemoteAddress = $connection.RemoteAddress
                        RemotePort = $connection.RemotePort
                        State = $connection.State
                    })
                }
            }
        }

        if (PortAtlas.Rules\Test-PortAtlasListener -Connection $connection) {
            $listenerKey = '{0}|{1}|{2}|{3}' -f (
                $connection.Protocol,
                $connection.LocalAddress,
                $connection.Port,
                $connection.ProcessId
            )
            if ($currentListenerKeys.Add($listenerKey)) {
                $currentListeners.Add($connection)
                $currentListenerMap[$listenerKey] = $connection
            }
        }
    }

    $script:lastConnectionKeys = $currentConnectionKeys
    $script:hasConnectionBaseline = $true

    while ($script:events.Count -gt 0 -and $script:events[0].Time -lt $now.AddMinutes(-5)) {
        $script:events.RemoveAt(0)
    }

    $events60 = @($script:events | Where-Object { $_.Time -ge $now.AddSeconds(-60) })

    foreach ($event in $script:events) {
        $event.BucketId = $script:bucketForPort[[int]$event.Port]
    }

    $previousHistory = @{}
    foreach ($definition in $script:bucketDefinitions) {
        if ($script:bucketHistories.ContainsKey($definition.Id)) {
            $previousHistory[$definition.Id] = @($script:bucketHistories[$definition.Id].ToArray())
        }
        else {
            $previousHistory[$definition.Id] = @()
        }
    }

    if ($script:hasListenerBaseline) {
        foreach ($listener in $currentListeners) {
            $listenerKey = '{0}|{1}|{2}|{3}' -f (
                $listener.Protocol,
                $listener.LocalAddress,
                $listener.Port,
                $listener.ProcessId
            )
            if (-not $script:previousListenerKeys.Contains($listenerKey)) {
                if ($script:historyFeatureEnabled) {
                    $noveltyProcessInfo = $processInfoByPid[[int]$listener.ProcessId]
                    if ($null -ne $noveltyProcessInfo) {
                        $noveltyApplicationKey = [string]$noveltyProcessInfo.HistoryApplicationKey
                        if ([string]::IsNullOrWhiteSpace($noveltyApplicationKey)) {
                            $noveltyApplicationKey = PortAtlas.History\Get-ApplicationHistoryKey `
                                -PlatformName $script:platformKey `
                                -ProcessInfo $noveltyProcessInfo
                        }
                        $script:listenerNoveltyEvents.Add([pscustomobject]@{
                            Time = $now
                            ApplicationKey = $noveltyApplicationKey
                            Port = [int]$listener.Port
                            Protocol = [string]$listener.Protocol
                        })
                    }
                }
                $lastAlert = $script:lastListenerAlerts[$listenerKey]
                if (
                    (
                        $null -eq $lastAlert -or
                        $lastAlert -lt $now.AddMinutes(-$script:listenerCooldownMinutes)
                    ) -and
                    -not $script:pendingListeners.ContainsKey($listenerKey)
                ) {
                    $script:pendingListeners[$listenerKey] = @{
                        FirstSeen = $now
                        Listener = $listener
                    }
                }
            }
        }

        foreach ($pendingKey in @($script:pendingListeners.Keys)) {
            if (-not $currentListenerMap.ContainsKey($pendingKey)) {
                $script:pendingListeners.Remove($pendingKey)
                continue
            }

            $pending = $script:pendingListeners[$pendingKey]
            if (($now - $pending.FirstSeen).TotalSeconds -lt $script:listenerPersistenceSeconds) {
                continue
            }

            $listener = $currentListenerMap[$pendingKey]
            $listenerProcessInfo = $processInfoByPid[[int]$listener.ProcessId]
            if ($null -eq $listenerProcessInfo) {
                $listenerProcessInfo = Resolve-ProcessInfo `
                    -ProcessId $listener.ProcessId `
                    -ProcessNameHint $listener.ProcessNameHint
            }
            $historyContext = Get-ListenerHistoryContext `
                -ProcessInfo $listenerProcessInfo `
                -Listener $listener
            $assessment = Get-ListenerAssessment `
                -Listener $listener `
                -HistoryContext $historyContext
            if ($assessment.ShouldShow) {
                $signalSignature = 'listener|{0}|{1}|{2}' -f (
                    $listener.Protocol,
                    $listener.Port,
                    $listener.ProcessId
                )
                $lastSignature = $script:lastSignalSignatures[$signalSignature]
                if (
                    $null -ne $lastSignature -and
                    $lastSignature -gt $now.AddMinutes(-$script:listenerCooldownMinutes)
                ) {
                    $script:pendingListeners.Remove($pendingKey)
                    continue
                }
                $readableAddress = $listener.LocalAddress
                if ($readableAddress -eq '::') {
                    $readableAddress = '[::]'
                }
                $listenerIsLoopback = (
                    $listener.LocalAddress -eq '::1' -or
                    $listener.LocalAddress -match '^127\.'
                )
                $listenerTitle = if ($listenerIsLoopback) {
                    '新增本机监听 {0}:{1}' -f $listener.Protocol, $listener.Port
                }
                else {
                    '新增外部监听 {0}:{1}' -f $listener.Protocol, $listener.Port
                }
                Add-Alert `
                    -Time $nowIso `
                    -Severity $assessment.Severity `
                    -Title $listenerTitle `
                    -Detail ("{0} · {1}（{2} · PID {3}）" -f $readableAddress, $assessment.ProcessInfo.Application, $assessment.ProcessInfo.ProcessName, $listener.ProcessId) `
                    -BucketId $listener.BucketId `
                    -PortNumber $listener.Port `
                    -Protocol $listener.Protocol `
                    -ProcessId $listener.ProcessId `
                    -Application $assessment.ProcessInfo.Application `
                    -ProcessName $assessment.ProcessInfo.ProcessName `
                    -LocalAddress $listener.LocalAddress `
                    -RemoteAddress $listener.RemoteAddress `
                    -RemotePort $listener.RemotePort `
                    -State $listener.State `
                    -RiskFactors $assessment.RiskFactors `
                    -RiskCodes $assessment.RiskCodes `
                    -Rule $assessment.Rule `
                    -RuleCode $assessment.RuleCode `
                    -Kind 'new_listener' `
                    -Score $assessment.Score `
                    -IdentitySource $assessment.ProcessInfo.IdentitySource `
                    -IdentityConfidence $assessment.ProcessInfo.IdentityConfidence
                $script:lastListenerAlerts[$pendingKey] = $now
                $script:lastSignalSignatures[$signalSignature] = $now
            }
            $script:pendingListeners.Remove($pendingKey)
        }
    }

    $script:previousListenerKeys = $currentListenerKeys
    $script:hasListenerBaseline = $true
    $listenerMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Restart()

    $bucketLookup = @{}
    foreach ($definition in $script:bucketDefinitions) {
        $bucketLookup[$definition.Id] = @{
            Definition = $definition
            EndpointCount = 0
            OccupiedPorts = [System.Collections.Generic.HashSet[int]]::new()
            StateCounts = @{}
            Established = 0
            Listening = 0
            Udp = 0
            New15 = 0
            New60 = 0
            Spark = [int[]]::new(12)
            PortGroups = @{}
        }
    }

    foreach ($connection in $connections) {
        $bucket = $bucketLookup[$connection.BucketId]
        $bucket.EndpointCount++
        [void]$bucket.OccupiedPorts.Add($connection.Port)
        $portKey = [string]$connection.Port
        if (-not $bucket.PortGroups.ContainsKey($portKey)) {
            $bucket.PortGroups[$portKey] = @{
                Port = $connection.Port
                Count = 0
                Protocols = [System.Collections.Generic.HashSet[string]]::new()
                States = @{}
                Addresses = [System.Collections.Generic.HashSet[string]]::new()
                ProcessIds = [System.Collections.Generic.HashSet[int]]::new()
            }
        }
        $portEntry = $bucket.PortGroups[$portKey]
        $portEntry.Count++
        [void]$portEntry.Protocols.Add($connection.Protocol)
        $stateKey = '{0} {1}' -f $connection.Protocol, $connection.State
        if (-not $portEntry.States.ContainsKey($stateKey)) {
            $portEntry.States[$stateKey] = 0
        }
        $portEntry.States[$stateKey]++
        [void]$portEntry.Addresses.Add($connection.LocalAddress)
        [void]$portEntry.ProcessIds.Add($connection.ProcessId)

        if (-not $bucket.StateCounts.ContainsKey($connection.State)) {
            $bucket.StateCounts[$connection.State] = 0
        }
        $bucket.StateCounts[$connection.State]++
        if ($connection.State -eq 'ESTABLISHED') {
            $bucket.Established++
        }
        if ($connection.Protocol -eq 'TCP' -and $connection.State -eq 'LISTENING') {
            $bucket.Listening++
        }
        if ($connection.Protocol -eq 'UDP') {
            $bucket.Udp++
        }
    }

    foreach ($event in $events60) {
        $bucket = $bucketLookup[$event.BucketId]
        $bucket.New60++
        if ($event.Time -ge $now.AddSeconds(-15)) {
            $bucket.New15++
        }
        $ageSeconds = [Math]::Min(59.999, [Math]::Max(0, ($now - $event.Time).TotalSeconds))
        $bin = 11 - [int][Math]::Floor($ageSeconds / 5)
        $bucket.Spark[$bin]++
    }

    $eventsByPort = @{}
    foreach ($event in $events60) {
        $portKey = [string]$event.Port
        if (-not $eventsByPort.ContainsKey($portKey)) {
            $eventsByPort[$portKey] = 0
        }
        $eventsByPort[$portKey]++
    }

    $observedSeconds = [Math]::Max(
        10,
        [Math]::Min(60, ($now - $script:observationStartedAt).TotalSeconds)
    )
    $observedMinutes = $observedSeconds / 60
    $globalRate = if ($observedMinutes -gt 0) { [Math]::Round($events60.Count / $observedMinutes, 1) } else { 0 }

    $bucketResults = New-Object System.Collections.Generic.List[object]
    foreach ($definition in $script:bucketDefinitions) {
        $bucket = $bucketLookup[$definition.Id]
        $rangeSize = $definition.End - $definition.Start + 1
        $rate = if ($observedMinutes -gt 0) { [Math]::Round($bucket.New60 / $observedMinutes, 1) } else { 0 }

        $history = $previousHistory[$definition.Id]
        $median = Get-Median -Values $history
        $surgeAssessment = Get-SurgeAssessment `
            -EndpointCount $bucket.EndpointCount `
            -Median $median `
            -SampleCount $script:sampleCount `
            -HistoryCount $history.Count `
            -Defaults $script:ruleDefaults `
            -ObservationPolicy $script:recallObservationPolicy
        if ($surgeAssessment.Candidate) {
            $lastBucketAlert = $script:lastBucketAlerts[$definition.Id]
            if (
                $null -eq $lastBucketAlert -or
                $lastBucketAlert -lt $now.AddMinutes(-$script:surgeCooldownMinutes)
            ) {
                $focusPortEntry = $null
                foreach ($candidatePortEntry in $bucket.PortGroups.Values) {
                    if ($null -eq $focusPortEntry -or $candidatePortEntry.Count -gt $focusPortEntry.Count) {
                        $focusPortEntry = $candidatePortEntry
                    }
                }
                $focusPortNumber = [int]$focusPortEntry.Port
                $focusPortCount = [int]$focusPortEntry.Count
                $focusConnection = $connections |
                    Where-Object { $_.Port -eq $focusPortNumber } |
                    Select-Object -First 1
                $focusProcess = @()
                $focusProcessId = @($focusPortEntry.ProcessIds | Select-Object -First 1)
                if ($focusProcessId.Count -gt 0) {
                    $focusProcessInfo = $processInfoByPid[[int]$focusProcessId[0]]
                    if ($null -ne $focusProcessInfo) {
                        $focusProcess = @($focusProcessInfo)
                    }
                }
                $delta = $bucket.EndpointCount - $median
                Add-Alert `
                    -Time $nowIso `
                    -Severity 'notice' `
                    -Title ("端口 {0} 连接数持续上升" -f $focusPortNumber) `
                    -Detail ("当前区段 {0} 个端点；历史中位数 {1:0.#}；增加 {2:0}；该端口占 {3} 个端点" -f $bucket.EndpointCount, $median, $delta, $focusPortCount) `
                    -BucketId $definition.Id `
                    -PortNumber $focusPortNumber `
                    -Protocol $(if ($focusConnection) { $focusConnection.Protocol } else { '' }) `
                    -ProcessId $(if ($focusProcess.Count -gt 0) { $focusProcess[0].ProcessId } else { 0 }) `
                    -Application $(if ($focusProcess.Count -gt 0) { $focusProcess[0].Application } else { '' }) `
                    -ProcessName $(if ($focusProcess.Count -gt 0) { $focusProcess[0].ProcessName } else { '' }) `
                    -LocalAddress $(if ($focusConnection) { $focusConnection.LocalAddress } else { '' }) `
                    -RemoteAddress $(if ($focusConnection) { $focusConnection.RemoteAddress } else { '' }) `
                    -RemotePort $(if ($focusConnection) { $focusConnection.RemotePort } else { 0 }) `
                    -State $(if ($focusConnection) { $focusConnection.State } else { '' }) `
                    -RiskFactors @(
                        '区段端点数量显著高于既有中位数',
                        ("较中位数增加 {0:0} 个端点" -f $delta),
                        ("约为历史中位数的 {0:0.0} 倍" -f $surgeAssessment.Ratio),
                        ("当前使用频率 {0}/分" -f $rate)
                    ) `
                    -RiskCodes @('connection_surge', 'endpoint_delta', 'frequency') `
                    -Rule (
                        '该信号需要至少 {0} 次历史样本，并显著超过固定区段的中位数后才会出现。' -f
                        $script:surgeHistorySamples
                    ) `
                    -RuleCode 'connection_surge' `
                    -Kind 'connection_surge' `
                    -Score $surgeAssessment.Score `
                    -IdentitySource $(if ($focusProcess.Count -gt 0) { $focusProcess[0].IdentitySource } else { '' }) `
                    -IdentityConfidence $(if ($focusProcess.Count -gt 0) { $focusProcess[0].IdentityConfidence } else { '' })
                $script:lastBucketAlerts[$definition.Id] = $now
            }
        }

        if (-not $script:bucketHistories.ContainsKey($definition.Id)) {
            $script:bucketHistories[$definition.Id] = [System.Collections.Generic.Queue[int]]::new()
        }
        $queue = $script:bucketHistories[$definition.Id]
        $queue.Enqueue([int]$bucket.EndpointCount)
        while ($queue.Count -gt $script:surgeHistorySamples) {
            [void]$queue.Dequeue()
        }

        $bucketResults.Add([pscustomobject]@{
            Id = $definition.Id
            Start = $definition.Start
            End = $definition.End
            Label = $definition.Label
            RangeSize = $rangeSize
            EndpointCount = $bucket.EndpointCount
            OccupiedPorts = $bucket.OccupiedPorts.Count
            Coverage = [Math]::Round(($bucket.OccupiedPorts.Count / $rangeSize) * 100, 3)
            Established = $bucket.Established
            Listening = $bucket.Listening
            Udp = $bucket.Udp
            New15 = $bucket.New15
            New60 = $bucket.New60
            RatePerMinute = $rate
            States = $bucket.StateCounts
            Spark = @($bucket.Spark)
            Ports = @()
            PortCount = $bucket.PortGroups.Count
            AlertCount = 0
            Severity = 'normal'
        })
    }
    $aggregationMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Restart()

    while ($script:alerts.Count -gt 0 -and $script:alerts[0].Time -lt $now.AddMinutes(-15).ToString('o')) {
        $script:alerts.RemoveAt(0)
    }

    $activePorts = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($connection in $connections) {
        [void]$activePorts.Add($connection.Port)
    }
    for ($index = $script:alerts.Count - 1; $index -ge 0; $index--) {
        $alert = $script:alerts[$index]
        $stillActive = if ($alert.Kind -eq 'new_listener') {
            $listenerKey = '{0}|{1}|{2}|{3}' -f (
                $alert.Protocol,
                $alert.LocalAddress,
                $alert.Port,
                $alert.ProcessId
            )
            $currentListenerKeys.Contains($listenerKey)
        }
        else {
            $activePorts.Contains([int]$alert.Port)
        }
        if (-not $stillActive) {
            $script:alerts.RemoveAt($index)
        }
    }

    foreach ($alert in $script:alerts) {
        $alert.BucketId = (Get-BucketDefinition -PortNumber $alert.Port).Id
    }

    $candidateAlerts = @(
        $script:alerts |
            Where-Object { [DateTime]::Parse($_.Time) -ge $now.AddMinutes(-10) }
    )
    $selectedPolicy = $script:observationPolicies[$script:observationThreshold]
    $recentAlerts = @(
        $candidateAlerts |
            Where-Object { [int]$_.Score -ge [int]$selectedPolicy.ShowScore } |
            ForEach-Object {
                $_.Severity = if ([int]$_.Score -ge [int]$selectedPolicy.HighScore) {
                    'high'
                }
                else {
                    'notice'
                }
                $_
            }
    )

    foreach ($alert in $recentAlerts) {
        $alertPortKey = [string]$alert.Port
        $relatedConnectionRows = @(
            $connections |
                Where-Object { [string]$_.Port -eq $alertPortKey }
        )
        $relatedEndpoints = @(
            $relatedConnectionRows |
                Select-Object -First 12 |
                ForEach-Object {
                    $processInfo = $processInfoByPid[[int]$_.ProcessId]
                    [pscustomobject]@{
                        Protocol = $_.Protocol
                        LocalAddress = $_.LocalAddress
                        LocalPort = $_.Port
                        RemoteAddress = $_.RemoteAddress
                        RemotePort = $_.RemotePort
                        State = $_.State
                        Application = $processInfo.Application
                        ProcessName = $processInfo.ProcessName
                        ProcessId = $_.ProcessId
                        IdentitySource = $processInfo.IdentitySource
                        IdentityConfidence = $processInfo.IdentityConfidence
                        CompanyName = $processInfo.CompanyName
                    }
                }
        )
        $relatedProcessDetails = @(
            $relatedConnectionRows |
                ForEach-Object { $_.ProcessId } |
                Sort-Object -Unique |
                Select-Object -First 8 |
                ForEach-Object { $processInfoByPid[[int]$_] }
        )
        $highlightFields = New-Object System.Collections.Generic.List[string]
        if ($alert.LocalAddress -in @('0.0.0.0', '::')) {
            $highlightFields.Add('LocalAddress')
        }
        if ($alert.Port -lt 1024 -or $alert.Port -ge 49152) {
            $highlightFields.Add('Port')
        }
        if ($alert.Application -eq '未知应用' -or $alert.ProcessName -like 'PID *') {
            $highlightFields.Add('Application')
        }

        $alert | Add-Member -NotePropertyName EndpointCount -NotePropertyValue $relatedConnectionRows.Count -Force
        $alert | Add-Member -NotePropertyName PortEndpointCount -NotePropertyValue $relatedConnectionRows.Count -Force
        $alert | Add-Member -NotePropertyName RelatedEndpoints -NotePropertyValue $relatedEndpoints -Force
        $alert | Add-Member -NotePropertyName ProcessDetails -NotePropertyValue $relatedProcessDetails -Force
        $alert | Add-Member -NotePropertyName HighlightFields -NotePropertyValue @($highlightFields.ToArray()) -Force
    }

    foreach ($bucketResult in $bucketResults) {
        $matchingAlerts = @($recentAlerts | Where-Object { $_.BucketId -eq $bucketResult.Id })
        $bucketResult.AlertCount = $matchingAlerts.Count
        if ($matchingAlerts.Count -gt 0) {
            if (@($matchingAlerts | Where-Object Severity -eq 'high').Count -gt 0) {
                $bucketResult.Severity = 'high'
            }
            else {
                $bucketResult.Severity = 'notice'
            }
        }
    }
    $alertsMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Restart()

    $exposureGroups = @{}
    foreach ($listener in $currentListeners) {
        if ($listener.LocalAddress -notin @('0.0.0.0', '::')) {
            continue
        }
        $exposureKey = '{0}|{1}|{2}' -f $listener.Protocol, $listener.Port, $listener.ProcessId
        if (-not $exposureGroups.ContainsKey($exposureKey)) {
            $exposureGroups[$exposureKey] = $listener
        }
    }

    $exposureItems = @(
        $exposureGroups.Values |
            ForEach-Object {
                $processInfo = $processInfoByPid[[int]$_.ProcessId]
                $isSystem = Test-SystemProcessName -ProcessName $processInfo.ProcessName
                $isUnknown = $processInfo.Application -eq '未知应用'
                $category = if ($isUnknown) { 'unknown' } elseif ($isSystem) { 'system' } else { 'application' }
                [pscustomobject]@{
                    Port = $_.Port
                    Protocol = $_.Protocol
                    Address = $_.LocalAddress
                    Application = $processInfo.Application
                    Process = $processInfo.ProcessName
                    ProcessId = $_.ProcessId
                    BucketId = $_.BucketId
                    Note = Get-PortNote -PortNumber $_.Port
                    Category = $category
                    Noteworthy = ($category -eq 'unknown' -or (-not $isSystem -and $_.Port -lt 1024))
                }
            } |
            Sort-Object Port, Protocol
    )
    $exposures = @($exposureItems | Select-Object -First 50)
    $exposureSystemCount = @($exposureItems | Where-Object Category -eq 'system').Count
    $exposureApplicationCount = @($exposureItems | Where-Object Category -eq 'application').Count
    $exposureUnknownCount = @($exposureItems | Where-Object Category -eq 'unknown').Count
    $exposureNoteworthyCount = @($exposureItems | Where-Object Noteworthy).Count
    $exposureMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Restart()

    $occupiedPorts = [System.Collections.Generic.HashSet[int]]::new()
    $listeningPorts = [System.Collections.Generic.HashSet[int]]::new()
    $establishedCount = 0
    foreach ($connection in $connections) {
        [void]$occupiedPorts.Add($connection.Port)
        if ($connection.State -eq 'ESTABLISHED') {
            $establishedCount++
        }
    }
    foreach ($listener in $currentListeners) {
        [void]$listeningPorts.Add($listener.Port)
    }

    Update-ApplicationHistory `
        -Listeners $currentListeners.ToArray() `
        -ProcessInfoByPid $processInfoByPid
    $historyMs = $stageWatch.ElapsedMilliseconds
    $stageWatch.Stop()
    $historyApplicationCount = if ($null -ne $script:applicationHistory) {
        $script:applicationHistory.applications.Count
    } else {
        0
    }
    $historyPortCount = if ($null -ne $script:applicationHistory) {
        @(
            $script:applicationHistory.applications.Values |
                ForEach-Object { $_.ports.Count }
        ) | Measure-Object -Sum | Select-Object -ExpandProperty Sum
    } else {
        0
    }

    $script:lastBucketSource = @{
        BucketLookup = $bucketLookup
        ProcessInfoByPid = $processInfoByPid
        EventsByPort = $eventsByPort
    }
    $sampleWatch.Stop()
    return [pscustomobject]@{
        ok = $true
        generatedAt = $nowIso
        startedAt = $startedAt.ToString('o')
        sampleIntervalSeconds = 5
        sampleDurationMs = $sampleWatch.ElapsedMilliseconds
        stageTimings = [pscustomobject]@{
            collect = $collectMs
            listeners = $listenerMs
            aggregation = $aggregationMs
            alerts = $alertsMs
            exposures = $exposureMs
            history = $historyMs
        }
        sampleCount = $script:sampleCount
        bucketCount = $script:bucketCount
        partitionMode = 'fixed-common'
        platform = $script:platformKey
        host = [Environment]::MachineName
        summary = [pscustomobject]@{
            platform = $script:platformKey
            platformName = $script:portProfile.displayName
            portProfile = $script:portProfile.displayName
            collector = $script:collectorName
            endpointCount = $connections.Count
            occupiedPorts = $occupiedPorts.Count
            listeningPorts = $listeningPorts.Count
            establishedConnections = $establishedCount
            newConnections60 = $events60.Count
            newConnectionsRate = $globalRate
            exposureCount = $exposureGroups.Count
            exposureSystemCount = $exposureSystemCount
            exposureApplicationCount = $exposureApplicationCount
            exposureUnknownCount = $exposureUnknownCount
            exposureNoteworthyCount = $exposureNoteworthyCount
            alertCount = $recentAlerts.Count
            candidateAlertCount = $candidateAlerts.Count
            threshold = $script:observationThreshold
            thresholdLabel = $selectedPolicy.Label
            thresholdScore = $selectedPolicy.ShowScore
            historyEnabled = $script:historyFeatureEnabled
            historyFolder = [IO.Path]::GetFullPath($historyRoot)
            historyFile = [IO.Path]::GetFullPath($historyFile)
            historyApplicationCount = [int]$historyApplicationCount
            historyPortCount = [int]$historyPortCount
            totalPortCount = 65536
        }
        buckets = $bucketResults.ToArray()
        alerts = @($recentAlerts | Sort-Object Time -Descending | Select-Object -First 30)
        exposures = @($exposures)
    }
}

function Reset-ObservationSession {
    $script:observationStartedAt = [DateTime]::UtcNow
    $script:events.Clear()
    $script:alerts.Clear()
    $script:pendingListeners = @{}
    $script:lastConnectionKeys = $null
    $script:previousListenerKeys = $null
    $script:hasConnectionBaseline = $false
    $script:hasListenerBaseline = $false
    $script:bucketHistories = @{}
    $script:lastBucketAlerts = @{}
    $script:lastListenerAlerts = @{}
    $script:lastSignalSignatures = @{}
    $script:listenerNoveltyEvents.Clear()
    $script:processInfoCache = @{}
    $script:processCacheRequests = 0
    $script:snapshotRequestCount = 0
    $script:sampleCount = 0
    $script:lastBucketSource = $null
    $script:cachedSnapshotBody = $null
    $script:cachedSnapshotAt = [DateTime]::MinValue
}

function Get-SnapshotResponseBody {
    $now = [DateTime]::UtcNow
    if (
        $null -ne $script:cachedSnapshotBody -and
        ($now - $script:cachedSnapshotAt).TotalMilliseconds -lt $script:snapshotReuseMilliseconds
    ) {
        return $script:cachedSnapshotBody
    }

    $snapshot = Get-Snapshot
    $json = $snapshot | ConvertTo-Json -Depth 10 -Compress
    $script:cachedSnapshotBody = [System.Text.Encoding]::UTF8.GetBytes($json)
    $script:cachedSnapshotAt = [DateTime]::UtcNow
    return $script:cachedSnapshotBody
}

function Read-HttpLine {
    param(
        [System.IO.StreamReader]$Reader,
        [int]$MaxLength = 8192
    )

    $builder = [System.Text.StringBuilder]::new([Math]::Min(256, $MaxLength))
    while ($true) {
        $next = $Reader.Read()
        if ($next -lt 0) {
            if ($builder.Length -eq 0) {
                return $null
            }
            break
        }
        if ($next -eq 10) {
            break
        }
        if ($next -eq 13) {
            continue
        }
        if ($builder.Length -ge $MaxLength) {
            throw [System.IO.InvalidDataException]::new(
                "HTTP line exceeds the $MaxLength character limit."
            )
        }
        [void]$builder.Append([char]$next)
    }
    return $builder.ToString()
}

function Write-HttpResponse {
    param(
        [System.Net.Sockets.NetworkStream]$Stream,
        [int]$StatusCode,
        [string]$Reason,
        [string]$ContentType,
        [byte[]]$Body
    )

    if ($null -eq $Body) {
        $Body = [byte[]]::new(0)
    }

    $headers = @(
        "HTTP/1.1 $StatusCode $Reason",
        "Content-Type: $ContentType",
        "Content-Length: $($Body.Length)",
        'Cache-Control: no-store, max-age=0',
        'X-Content-Type-Options: nosniff',
        'X-Frame-Options: DENY',
        'Referrer-Policy: no-referrer',
        "Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'",
        'Connection: close',
        '',
        ''
    ) -join "`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($Body.Length -gt 0) {
        $Stream.Write($Body, 0, $Body.Length)
    }
    $Stream.Flush()
}

Set-Content -LiteralPath $pidFile -Value $PID -Encoding ASCII
Write-AppLog ("starting on http://127.0.0.1:{0}/" -f $Port)
Initialize-ApplicationHistory

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
try {
    $listener.Start()
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 1000
            $client.SendTimeout = 10000
            $client.NoDelay = $true
            $stream = $client.GetStream()
            $reader = [System.IO.StreamReader]::new(
                $stream,
                [System.Text.Encoding]::ASCII,
                $false,
                1024,
                $true
            )
            $requestLine = Read-HttpLine -Reader $reader -MaxLength 4096
            $requestHeaders = @{}
            $headerCount = 0
            $headerCharacters = 0
            while (
                $null -ne ($headerLine = Read-HttpLine -Reader $reader -MaxLength 8192) -and
                $headerLine.Length -gt 0
            ) {
                $headerCount++
                $headerCharacters += $headerLine.Length
                if ($headerCount -gt 64) {
                    throw [System.IO.InvalidDataException]::new(
                        'Too many HTTP request headers.'
                    )
                }
                if ($headerCharacters -gt 32768) {
                    throw [System.IO.InvalidDataException]::new(
                        'HTTP request headers exceed the total size limit.'
                    )
                }
                $separatorIndex = $headerLine.IndexOf(':')
                if ($separatorIndex -gt 0) {
                    $headerName = $headerLine.Substring(0, $separatorIndex).Trim().ToLowerInvariant()
                    $headerValue = $headerLine.Substring($separatorIndex + 1).Trim()
                    if ($requestHeaders.ContainsKey($headerName)) {
                        throw [System.IO.InvalidDataException]::new(
                            "Duplicate HTTP request header: $headerName"
                        )
                    }
                    $requestHeaders[$headerName] = $headerValue
                }
            }

            if ([string]::IsNullOrWhiteSpace($requestLine)) {
                continue
            }

            $requestParts = $requestLine -split ' '
            if ($requestParts.Count -lt 2) {
                continue
            }
            $method = $requestParts[0]
            $requestTarget = $requestParts[1]
            $hostHeader = [string]$requestHeaders['host']
            if (
                [string]::IsNullOrWhiteSpace($hostHeader) -or
                $hostHeader -notmatch '^(127\.0\.0\.1|localhost|\[::1\])(?::[0-9]{1,5})?$'
            ) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Host not allowed"}')
                Write-HttpResponse -Stream $stream -StatusCode 403 -Reason 'Forbidden' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }
            if (-not $requestTarget.StartsWith('/') -or $requestTarget.StartsWith('//')) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Invalid request target"}')
                Write-HttpResponse -Stream $stream -StatusCode 400 -Reason 'Bad Request' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }
            $targetUri = [Uri]('http://127.0.0.1' + $requestTarget)
            $path = $targetUri.AbsolutePath

            if ($method -notin @('GET', 'POST')) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }
            if (
                $method -eq 'POST' -and
                $path -notin @(
                    '/api/snapshot',
                    '/api/new-session',
                    '/api/threshold',
                    '/api/history',
                    '/api/history/reveal',
                    '/api/bucket',
                    '/api/shutdown'
                )
            ) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }
            $origin = [string]$requestHeaders['origin']
            if (
                -not [string]::IsNullOrWhiteSpace($origin) -and
                $origin -notmatch '^http://(127\.0\.0\.1|localhost|\[::1\])(?::[0-9]{1,5})?/?$'
            ) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Origin not allowed"}')
                Write-HttpResponse -Stream $stream -StatusCode 403 -Reason 'Forbidden' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }
            $fetchSite = [string]$requestHeaders['sec-fetch-site']
            if (
                -not [string]::IsNullOrWhiteSpace($fetchSite) -and
                $fetchSite -notin @('same-origin', 'none')
            ) {
                $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Cross-site request not allowed"}')
                Write-HttpResponse -Stream $stream -StatusCode 403 -Reason 'Forbidden' -ContentType 'application/json; charset=utf-8' -Body $body
                continue
            }

            switch ($path) {
                '/' {
                    $asset = Get-StaticAssetBytes -FileName 'index.html' -ContentType 'text/html; charset=utf-8'
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType $asset.ContentType -Body $asset.Body
                }
                '/index.html' {
                    $asset = Get-StaticAssetBytes -FileName 'index.html' -ContentType 'text/html; charset=utf-8'
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType $asset.ContentType -Body $asset.Body
                }
                '/styles.css' {
                    $asset = Get-StaticAssetBytes -FileName 'styles.css' -ContentType 'text/css; charset=utf-8'
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType $asset.ContentType -Body $asset.Body
                }
                '/app.js' {
                    $asset = Get-StaticAssetBytes -FileName 'app.js' -ContentType 'application/javascript; charset=utf-8'
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType $asset.ContentType -Body $asset.Body
                }
                '/api/health' {
                    $health = [pscustomobject]@{
                        ok = $true
                        service = 'port-atlas'
                        pid = $PID
                        port = $Port
                        instanceId = $script:instanceId
                        serverPath = $script:serverPath
                        processPath = $script:processPath
                        startedAt = $startedAt.ToString('o')
                        uptimeSeconds = [Math]::Round(([DateTime]::UtcNow - $startedAt).TotalSeconds)
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes(($health | ConvertTo-Json -Compress))
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/snapshot' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $body = [byte[]](Get-SnapshotResponseBody)
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                    $script:snapshotRequestCount++
                    $maintenanceNow = [DateTime]::UtcNow
                    if (
                        $script:snapshotRequestCount % $script:maintenanceIntervalRequests -eq 0 -and
                        ($maintenanceNow - $script:lastMaintenanceAt).TotalSeconds -ge $script:maintenanceIntervalSeconds
                    ) {
                        [GC]::Collect()
                        [GC]::WaitForPendingFinalizers()
                        [GC]::Collect()
                        $script:lastMaintenanceAt = $maintenanceNow
                    }
                }
                '/api/new-session' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    Reset-ObservationSession
                    $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":true}')
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/threshold' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $thresholdName = ''
                    if ($targetUri.Query -match '(?:^|[?&])value=(precision|balanced|recall)(?:&|$)') {
                        $thresholdName = $Matches[1].ToLowerInvariant()
                    }
                    if (-not $script:observationPolicies.ContainsKey($thresholdName)) {
                        $body = [System.Text.Encoding]::UTF8.GetBytes(
                            '{"ok":false,"error":"Unknown observation threshold"}'
                        )
                        Write-HttpResponse -Stream $stream -StatusCode 400 -Reason 'Bad Request' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $script:observationThreshold = $thresholdName
                    $script:cachedSnapshotBody = $null
                    $selectedThreshold = $script:observationPolicies[$thresholdName]
                    $thresholdResponse = [pscustomobject]@{
                        ok = $true
                        threshold = $thresholdName
                        thresholdLabel = $selectedThreshold.Label
                        thresholdScore = $selectedThreshold.ShowScore
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes(
                        ($thresholdResponse | ConvertTo-Json -Compress)
                    )
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/history' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    if ($targetUri.Query -match '(?:^|[?&])reset=true(?:&|$)') {
                        Reset-ApplicationHistory
                    }
                    else {
                        $historyEnabledValue = ''
                        if ($targetUri.Query -match '(?:^|[?&])enabled=(true|false)(?:&|$)') {
                            $historyEnabledValue = $Matches[1].ToLowerInvariant()
                        }
                        if ($historyEnabledValue -notin @('true', 'false')) {
                            $body = [System.Text.Encoding]::UTF8.GetBytes(
                                '{"ok":false,"error":"Invalid history setting"}'
                            )
                            Write-HttpResponse -Stream $stream -StatusCode 400 -Reason 'Bad Request' -ContentType 'application/json; charset=utf-8' -Body $body
                            continue
                        }
                        Set-ApplicationHistoryEnabled -Enabled ($historyEnabledValue -eq 'true')
                    }
                    $historyResponse = [pscustomobject]@{
                        ok = $true
                        enabled = $script:historyFeatureEnabled
                        folder = [IO.Path]::GetFullPath($historyRoot)
                        file = [IO.Path]::GetFullPath($historyFile)
                        applicationCount = $script:applicationHistory.applications.Count
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes(
                        ($historyResponse | ConvertTo-Json -Compress)
                    )
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/history/reveal' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    [IO.Directory]::CreateDirectory($historyRoot) | Out-Null
                    if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
                        [Runtime.InteropServices.OSPlatform]::Windows
                    )) {
                        Start-Process -FilePath 'explorer.exe' -ArgumentList @($historyRoot) | Out-Null
                    }
                    elseif ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
                        [Runtime.InteropServices.OSPlatform]::OSX
                    )) {
                        Start-Process -FilePath 'open' -ArgumentList @($historyRoot) | Out-Null
                    }
                    else {
                        Start-Process -FilePath 'xdg-open' -ArgumentList @($historyRoot) | Out-Null
                    }
                    $revealResponse = [pscustomobject]@{
                        ok = $true
                        folder = [IO.Path]::GetFullPath($historyRoot)
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes(
                        ($revealResponse | ConvertTo-Json -Compress)
                    )
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/bucket' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $bucketId = 0
                    if (
                        $targetUri.Query -notmatch '(?:^|[?&])id=(?<bucket>[0-9]{1,2})(?:&|$)' -or
                        -not [int]::TryParse($Matches.bucket, [ref]$bucketId) -or
                        $bucketId -lt 1 -or
                        $bucketId -gt $script:bucketCount
                    ) {
                        $body = [System.Text.Encoding]::UTF8.GetBytes(
                            '{"ok":false,"error":"Invalid bucket id"}'
                        )
                        Write-HttpResponse -Stream $stream -StatusCode 400 -Reason 'Bad Request' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    if ($null -eq $script:lastBucketSource) {
                        $body = [System.Text.Encoding]::UTF8.GetBytes(
                            '{"ok":false,"error":"No current snapshot"}'
                        )
                        Write-HttpResponse -Stream $stream -StatusCode 409 -Reason 'Conflict' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $bucketDefinition = $script:bucketDefinitions[$bucketId - 1]
                    $bucketResponse = [pscustomobject]@{
                        ok = $true
                        bucketId = $bucketId
                        start = $bucketDefinition.Start
                        end = $bucketDefinition.End
                        ports = @(Get-BucketPortDetails -BucketId $bucketId)
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes(
                        ($bucketResponse | ConvertTo-Json -Depth 10 -Compress)
                    )
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                }
                '/api/shutdown' {
                    if ($method -ne 'POST') {
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Method not allowed"}')
                        Write-HttpResponse -Stream $stream -StatusCode 405 -Reason 'Method Not Allowed' -ContentType 'application/json; charset=utf-8' -Body $body
                        continue
                    }
                    $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":true}')
                    Write-HttpResponse -Stream $stream -StatusCode 200 -Reason 'OK' -ContentType 'application/json; charset=utf-8' -Body $body
                    $script:shutdownRequested = $true
                }
                '/favicon.ico' {
                    Write-HttpResponse -Stream $stream -StatusCode 204 -Reason 'No Content' -ContentType 'image/x-icon' -Body ([byte[]]::new(0))
                }
                default {
                    $body = [System.Text.Encoding]::UTF8.GetBytes('{"ok":false,"error":"Not found"}')
                    Write-HttpResponse -Stream $stream -StatusCode 404 -Reason 'Not Found' -ContentType 'application/json; charset=utf-8' -Body $body
                }
            }
            if ($script:shutdownRequested) {
                break
            }
        }
        catch {
            $isClientDisconnect = $false
            $exception = $_.Exception
            while ($null -ne $exception) {
                if (
                    $exception -is [System.IO.IOException] -or
                    $exception -is [System.Net.Sockets.SocketException] -or
                    $exception -is [System.ObjectDisposedException]
                ) {
                    $isClientDisconnect = $true
                    break
                }
                $exception = $exception.InnerException
            }
            if ($isClientDisconnect) {
                Write-AppLog 'client disconnected before the response completed'
            }
            else {
                Write-AppLog (
                    "request failed: " + $_.Exception.Message +
                    [Environment]::NewLine + $_.Exception.ToString() +
                    [Environment]::NewLine + $_.ScriptStackTrace
                )
            }
        }
        finally {
            if ($null -ne $client) {
                $client.Close()
            }
        }
    }
}
catch {
    Write-AppLog (
        "server stopped unexpectedly: " + $_.Exception.Message +
        [Environment]::NewLine + $_.Exception.ToString() +
        [Environment]::NewLine + $_.ScriptStackTrace
    )
    throw
}
finally {
    Save-ApplicationHistory
    try {
        $listener.Stop()
    }
    catch {
    }

    try {
        if (Test-Path -LiteralPath $pidFile) {
            $storedPid = [int](Get-Content -LiteralPath $pidFile -Raw)
            if ($storedPid -eq $PID) {
                Remove-Item -LiteralPath $pidFile -Force
            }
        }
    }
    catch {
    }
    Write-AppLog 'stopped'
}
