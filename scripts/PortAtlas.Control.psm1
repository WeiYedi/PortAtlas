Set-StrictMode -Version 2.0

$script:ProjectRoot = Split-Path -Parent $PSScriptRoot

function Get-PortAtlasServerPath {
    return [IO.Path]::GetFullPath((
        Join-Path (Join-Path $script:ProjectRoot 'src') 'server.ps1'
    ))
}

function Get-PortAtlasPathComparison {
    if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows
    )) {
        return [StringComparison]::OrdinalIgnoreCase
    }
    return [StringComparison]::Ordinal
}

function Get-PortAtlasBaseUrl {
    param([int]$Port)
    return "http://127.0.0.1:$Port/"
}

function Get-PortAtlasObjectPropertyValue {
    param(
        [object]$Object,
        [string]$Name
    )

    if ($null -eq $Object) {
        return $null
    }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }
    return $property.Value
}

function Get-PortAtlasProcessCommandLine {
    param([int]$ProcessId)

    if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows
    )) {
        $processInfo = Get-CimInstance -ClassName Win32_Process `
            -Filter "ProcessId = $ProcessId" `
            -ErrorAction Stop
        return [string]$processInfo.CommandLine
    }

    $procCommandLine = "/proc/$ProcessId/cmdline"
    if (Test-Path -LiteralPath $procCommandLine) {
        $bytes = [IO.File]::ReadAllBytes($procCommandLine)
        return [Text.Encoding]::UTF8.GetString($bytes).Replace([char]0, ' ').Trim()
    }

    $psPath = if (Test-Path -LiteralPath '/bin/ps') { '/bin/ps' } else { '/usr/bin/ps' }
    return (@(& $psPath -ww -p "$ProcessId" -o command= 2>$null) -join ' ').Trim()
}

function Test-PortAtlasIdentity {
    param(
        [object]$Health,
        [string]$ExpectedServerPath,
        [int]$ExpectedPort
    )

    if ($null -eq $Health) {
        return $false
    }
    $healthOk = Get-PortAtlasObjectPropertyValue -Object $Health -Name 'ok'
    $healthService = Get-PortAtlasObjectPropertyValue -Object $Health -Name 'service'
    $healthPort = Get-PortAtlasObjectPropertyValue -Object $Health -Name 'port'
    $healthInstanceId = [string](Get-PortAtlasObjectPropertyValue -Object $Health -Name 'instanceId')
    if (
        $healthOk -ne $true -or
        $healthService -ne 'port-atlas' -or
        [string]$healthPort -ne [string]$ExpectedPort -or
        $healthInstanceId -notmatch '^[0-9a-fA-F]{32}$'
    ) {
        return $false
    }

    $healthPid = Get-PortAtlasObjectPropertyValue -Object $Health -Name 'pid'
    $processId = 0
    if (-not [int]::TryParse([string]$healthPid, [ref]$processId) -or $processId -le 0) {
        return $false
    }

    $comparison = Get-PortAtlasPathComparison
    $normalizedExpectedServerPath = [IO.Path]::GetFullPath($ExpectedServerPath)
    $healthServerPath = [string](Get-PortAtlasObjectPropertyValue -Object $Health -Name 'serverPath')
    try {
        $normalizedHealthServerPath = [IO.Path]::GetFullPath($healthServerPath)
    }
    catch {
        return $false
    }
    if (-not [string]::Equals(
        $normalizedExpectedServerPath,
        $normalizedHealthServerPath,
        $comparison
    )) {
        return $false
    }

    $process = $null
    try {
        $process = Get-Process -Id $processId -ErrorAction Stop
        if ($process.ProcessName -notin @('powershell', 'pwsh')) {
            return $false
        }
        $healthProcessPath = [string](Get-PortAtlasObjectPropertyValue -Object $Health -Name 'processPath')
        if (
            -not [string]::IsNullOrWhiteSpace($healthProcessPath) -and
            -not [string]::IsNullOrWhiteSpace([string]$process.Path)
        ) {
            $normalizedHealthProcessPath = [IO.Path]::GetFullPath($healthProcessPath)
            $normalizedProcessPath = [IO.Path]::GetFullPath([string]$process.Path)
            if (-not [string]::Equals(
                $normalizedHealthProcessPath,
                $normalizedProcessPath,
                $comparison
            )) {
                return $false
            }
        }
    }
    catch {
        return $false
    }
    finally {
        if ($null -ne $process) {
            $process.Dispose()
        }
    }

    try {
        $commandLine = Get-PortAtlasProcessCommandLine -ProcessId $processId
    }
    catch {
        return $false
    }
    if (
        [string]::IsNullOrWhiteSpace($commandLine) -or
        $commandLine.IndexOf($normalizedExpectedServerPath, $comparison) -lt 0
    ) {
        return $false
    }

    $commandLinePort = 0
    if (
        $commandLine -notmatch '(?i)(?:^|\s)-Port(?:\s+|:)(?:"?)(?<port>\d+)' -or
        -not [int]::TryParse($Matches.port, [ref]$commandLinePort) -or
        $commandLinePort -ne $ExpectedPort
    ) {
        return $false
    }
    return $true
}

function Get-PortAtlasVerifiedHealth {
    param(
        [string]$BaseUrl,
        [string]$ExpectedServerPath = (Get-PortAtlasServerPath),
        [int]$ExpectedPort
    )

    try {
        $health = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + '/api/health') -TimeoutSec 1
    }
    catch {
        return $null
    }

    if (Test-PortAtlasIdentity `
        -Health $health `
        -ExpectedServerPath $ExpectedServerPath `
        -ExpectedPort $ExpectedPort
    ) {
        return $health
    }
    return $null
}

function Test-PortAtlasService {
    param(
        [string]$BaseUrl,
        [string]$ExpectedServerPath = (Get-PortAtlasServerPath),
        [int]$ExpectedPort
    )

    $health = Get-PortAtlasVerifiedHealth `
        -BaseUrl $BaseUrl `
        -ExpectedServerPath $ExpectedServerPath `
        -ExpectedPort $ExpectedPort
    return ($null -ne $health)
}

function Test-PortAtlasPortOpen {
    param([int]$Port)

    $client = [Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync([Net.IPAddress]::Loopback, $Port)
        return ($task.Wait(500) -and $client.Connected)
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

function Get-PowerShellExecutable {
    $process = $null
    try {
        $process = Get-Process -Id $PID -ErrorAction Stop
        if ($process.Path) {
            return $process.Path
        }
    }
    catch {
    }
    finally {
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
    if (Get-Command pwsh -ErrorAction SilentlyContinue) {
        return (Get-Command pwsh).Source
    }
    if (Get-Command powershell -ErrorAction SilentlyContinue) {
        return (Get-Command powershell).Source
    }
    throw 'PowerShell executable could not be located.'
}

function Open-PortAtlasPage {
    param([string]$BaseUrl)

    if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows
    )) {
        Start-Process -FilePath $BaseUrl
    }
    elseif ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::OSX
    )) {
        Start-Process -FilePath 'open' -ArgumentList $BaseUrl
    }
    else {
        Start-Process -FilePath 'xdg-open' -ArgumentList $BaseUrl
    }
}

Export-ModuleMember -Function @(
    'Get-PortAtlasServerPath',
    'Get-PortAtlasBaseUrl',
    'Get-PortAtlasProcessCommandLine',
    'Test-PortAtlasIdentity',
    'Get-PortAtlasVerifiedHealth',
    'Test-PortAtlasService',
    'Test-PortAtlasPortOpen',
    'Get-PowerShellExecutable',
    'Open-PortAtlasPage'
)
