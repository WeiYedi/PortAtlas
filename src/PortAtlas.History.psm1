Set-StrictMode -Version 2.0

function Get-PortAtlasHistoryPaths {
    param([string]$ProjectRoot)

    $root = [IO.Path]::GetFullPath($ProjectRoot)
    $folder = [IO.Path]::GetFullPath((Join-Path $root 'runtime-data'))
    return [pscustomobject]@{
        Folder = $folder
        File = [IO.Path]::GetFullPath((Join-Path $folder 'application-port-history.json'))
    }
}

function Get-HistoryPropertyValue {
    param(
        [object]$Object,
        [string]$Name,
        [object]$Fallback = $null
    )

    if ($null -eq $Object) {
        return $Fallback
    }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $Fallback
    }
    return $property.Value
}

function New-PortAtlasHistory {
    param([bool]$Enabled = $true)

    $now = [DateTime]::UtcNow.ToString('o')
    return @{
        schemaVersion = 1
        enabled = $Enabled
        createdAt = $now
        updatedAt = $now
        applications = @{}
    }
}

function Read-PortAtlasHistory {
    param(
        [string]$Path,
        [bool]$DefaultEnabled = $true
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return New-PortAtlasHistory -Enabled $DefaultEnabled
    }

    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $parsed = $raw | ConvertFrom-Json
    $history = New-PortAtlasHistory -Enabled (
        [bool](Get-HistoryPropertyValue -Object $parsed -Name 'enabled' -Fallback $DefaultEnabled)
    )
    $history.createdAt = [string](Get-HistoryPropertyValue `
        -Object $parsed `
        -Name 'createdAt' `
        -Fallback $history.createdAt)
    $history.updatedAt = [string](Get-HistoryPropertyValue `
        -Object $parsed `
        -Name 'updatedAt' `
        -Fallback $history.updatedAt)

    $applications = Get-HistoryPropertyValue -Object $parsed -Name 'applications'
    if ($null -ne $applications) {
        foreach ($applicationProperty in $applications.PSObject.Properties) {
            $sourceApplication = $applicationProperty.Value
            $application = @{
                application = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'application' -Fallback '未知应用')
                processName = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'processName' -Fallback '')
                identitySource = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'identitySource' -Fallback 'unknown')
                identityConfidence = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'identityConfidence' -Fallback 'none')
                executablePaths = @(Get-HistoryPropertyValue -Object $sourceApplication -Name 'executablePaths' -Fallback @())
                firstSeen = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'firstSeen' -Fallback '')
                lastSeen = [string](Get-HistoryPropertyValue -Object $sourceApplication -Name 'lastSeen' -Fallback '')
                observationCount = [int](Get-HistoryPropertyValue -Object $sourceApplication -Name 'observationCount' -Fallback 0)
                ports = @{}
            }
            $ports = Get-HistoryPropertyValue -Object $sourceApplication -Name 'ports'
            if ($null -ne $ports) {
                foreach ($portProperty in $ports.PSObject.Properties) {
                    $sourcePort = $portProperty.Value
                    $application.ports[$portProperty.Name] = @{
                        protocol = [string](Get-HistoryPropertyValue -Object $sourcePort -Name 'protocol' -Fallback '')
                        port = [int](Get-HistoryPropertyValue -Object $sourcePort -Name 'port' -Fallback 0)
                        localAddresses = @(Get-HistoryPropertyValue -Object $sourcePort -Name 'localAddresses' -Fallback @())
                        firstSeen = [string](Get-HistoryPropertyValue -Object $sourcePort -Name 'firstSeen' -Fallback '')
                        lastSeen = [string](Get-HistoryPropertyValue -Object $sourcePort -Name 'lastSeen' -Fallback '')
                        observationCount = [int](Get-HistoryPropertyValue -Object $sourcePort -Name 'observationCount' -Fallback 0)
                    }
                }
            }
            $history.applications[$applicationProperty.Name] = $application
        }
    }
    return $history
}

function Write-PortAtlasHistory {
    param(
        [object]$History,
        [string]$Path
    )

    $directory = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }
    $History.updatedAt = [DateTime]::UtcNow.ToString('o')
    $json = $History | ConvertTo-Json -Depth 10
    $temporaryPath = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temporaryPath, $json, [Text.UTF8Encoding]::new($false))
        [IO.File]::Copy($temporaryPath, $Path, $true)
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) {
            [IO.File]::Delete($temporaryPath)
        }
    }
}

function Get-ApplicationHistoryKey {
    param(
        [string]$PlatformName,
        [object]$ProcessInfo
    )

    $normalizedProcess = [string](Get-HistoryPropertyValue `
        -Object $ProcessInfo `
        -Name 'NormalizedProcessName' `
        -Fallback '')
    if ([string]::IsNullOrWhiteSpace($normalizedProcess)) {
        $normalizedProcess = ([string](Get-HistoryPropertyValue `
            -Object $ProcessInfo `
            -Name 'ProcessName' `
            -Fallback 'unknown')).ToLowerInvariant()
    }
    $executablePath = [string](Get-HistoryPropertyValue `
        -Object $ProcessInfo `
        -Name 'ExecutablePath' `
        -Fallback '')
    $pathIdentity = 'nopath'
    if (-not [string]::IsNullOrWhiteSpace($executablePath)) {
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $pathForHash = if ($PlatformName -eq 'windows') {
                $executablePath.ToLowerInvariant()
            }
            else {
                $executablePath
            }
            $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($pathForHash))
            $pathIdentity = ([BitConverter]::ToString($hash).Replace('-', '')).Substring(0, 12).ToLowerInvariant()
        }
        finally {
            $sha.Dispose()
        }
    }
    return '{0}|{1}|{2}' -f $PlatformName, $normalizedProcess, $pathIdentity
}

function Get-ApplicationPortHistoryContext {
    param(
        [object]$History,
        [string]$ApplicationKey,
        [int]$PortNumber,
        [string]$Protocol
    )

    if ($null -eq $History -or -not [bool]$History.enabled) {
        return [pscustomobject]@{
            Enabled = $false
            IsNewApplication = $false
            IsNewUnknownApplication = $false
            IsUncommonApplicationPort = $false
            IsNewGlobalPort = $false
            ApplicationObservationCount = 0
            ApplicationPortCount = 0
        }
    }

    $portKey = '{0}:{1}' -f $Protocol.ToUpperInvariant(), $PortNumber
    $application = $null
    $isNewApplication = -not $History.applications.ContainsKey($ApplicationKey)
    if (-not $isNewApplication) {
        $application = $History.applications[$ApplicationKey]
    }
    $isKnownPort = $false
    $applicationObservationCount = 0
    $applicationPortCount = 0
    if ($null -ne $application) {
        $applicationObservationCount = [int]$application.observationCount
        $applicationPortCount = $application.ports.Count
        $isKnownPort = $application.ports.ContainsKey($portKey)
    }

    $isGlobalPortKnown = $false
    foreach ($historyApplication in $History.applications.Values) {
        if ($historyApplication.ports.ContainsKey($portKey)) {
            $isGlobalPortKnown = $true
            break
        }
    }

    return [pscustomobject]@{
        Enabled = $true
        IsNewApplication = $isNewApplication
        IsUncommonApplicationPort = (
            -not $isNewApplication -and
            $applicationObservationCount -ge 2 -and
            $applicationPortCount -gt 0 -and
            -not $isKnownPort
        )
        IsNewGlobalPort = -not $isGlobalPortKnown
        ApplicationObservationCount = $applicationObservationCount
        ApplicationPortCount = $applicationPortCount
    }
}

function Add-ApplicationPortObservation {
    param(
        [object]$History,
        [string]$ApplicationKey,
        [object]$ProcessInfo,
        [object]$Listener,
        [int]$MaxApplications = 500,
        [int]$MaxPortsPerApplication = 256
    )

    if ($null -eq $History -or -not [bool]$History.enabled) {
        return $false
    }
    $now = [DateTime]::UtcNow.ToString('o')
    if (-not $History.applications.ContainsKey($ApplicationKey)) {
        if ($History.applications.Count -ge $MaxApplications) {
            $oldestKey = @(
                $History.applications.GetEnumerator() |
                    Sort-Object { [string]$_.Value.lastSeen } |
                    Select-Object -First 1
            )
            if ($oldestKey.Count -gt 0) {
                $History.applications.Remove($oldestKey[0].Key)
            }
        }
        $History.applications[$ApplicationKey] = @{
            application = [string]$ProcessInfo.Application
            processName = [string]$ProcessInfo.ProcessName
            identitySource = [string]$ProcessInfo.IdentitySource
            identityConfidence = [string]$ProcessInfo.IdentityConfidence
            executablePaths = @()
            firstSeen = $now
            lastSeen = $now
            observationCount = 0
            ports = @{}
        }
    }

    $application = $History.applications[$ApplicationKey]
    $application.application = [string]$ProcessInfo.Application
    $application.processName = [string]$ProcessInfo.ProcessName
    $application.identitySource = [string]$ProcessInfo.IdentitySource
    $application.identityConfidence = [string]$ProcessInfo.IdentityConfidence
    $application.lastSeen = $now
    $application.observationCount = [int]$application.observationCount + 1
    $executablePath = [string]$ProcessInfo.ExecutablePath
    if (
        -not [string]::IsNullOrWhiteSpace($executablePath) -and
        $application.executablePaths -notcontains $executablePath
    ) {
        $application.executablePaths = @(
            @($application.executablePaths) + $executablePath |
                Select-Object -Last 3
        )
    }

    $portKey = '{0}:{1}' -f $Listener.Protocol.ToUpperInvariant(), $Listener.Port
    $isNewPort = -not $application.ports.ContainsKey($portKey)
    if ($isNewPort) {
        if ($application.ports.Count -ge $MaxPortsPerApplication) {
            $oldestPortKey = @(
                $application.ports.GetEnumerator() |
                    Sort-Object { [string]$_.Value.lastSeen } |
                    Select-Object -First 1
            )
            if ($oldestPortKey.Count -gt 0) {
                $application.ports.Remove($oldestPortKey[0].Key)
            }
        }
        $application.ports[$portKey] = @{
            protocol = $Listener.Protocol.ToUpperInvariant()
            port = [int]$Listener.Port
            localAddresses = @()
            firstSeen = $now
            lastSeen = $now
            observationCount = 0
        }
    }

    $portRecord = $application.ports[$portKey]
    $portRecord.lastSeen = $now
    $portRecord.observationCount = [int]$portRecord.observationCount + 1
    if ($portRecord.localAddresses -notcontains $Listener.LocalAddress) {
        $portRecord.localAddresses = @(
            @($portRecord.localAddresses) + $Listener.LocalAddress |
                Select-Object -Last 5
        )
    }
    return (
        $isNewPort -or
        [int]$application.observationCount -eq 1
    )
}

Export-ModuleMember -Function @(
    'Get-PortAtlasHistoryPaths',
    'New-PortAtlasHistory',
    'Read-PortAtlasHistory',
    'Write-PortAtlasHistory',
    'Get-ApplicationHistoryKey',
    'Get-ApplicationPortHistoryContext',
    'Add-ApplicationPortObservation'
)
