param(
    [ValidateSet('start', 'stop', 'status')]
    [string]$Action = 'start',
    [int]$Port = 18765,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourceRoot = Join-Path $projectRoot 'src'
$pidFile = Join-Path $sourceRoot ("server-{0}.pid" -f $Port)

Import-Module (Join-Path $PSScriptRoot 'PortAtlas.Control.psm1') -Force

$serverPath = Get-PortAtlasServerPath
$baseUrl = Get-PortAtlasBaseUrl -Port $Port

function Remove-StalePortAtlasPidFile {
    if (-not (Test-Path -LiteralPath $pidFile)) {
        return
    }
    try {
        $storedPid = [int](Get-Content -LiteralPath $pidFile -Raw)
        if ($null -eq (Get-Process -Id $storedPid -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
        }
    }
    catch {
    }
}

switch ($Action) {
    'start' {
        $health = Get-PortAtlasVerifiedHealth `
            -BaseUrl $baseUrl `
            -ExpectedServerPath $serverPath `
            -ExpectedPort $Port
        if ($null -ne $health) {
            if (-not $NoBrowser) {
                Open-PortAtlasPage -BaseUrl $baseUrl
            }
            exit 0
        }
        if (Test-PortAtlasPortOpen -Port $Port) {
            throw "Port $Port is occupied by a service that could not be verified as this Port Atlas installation."
        }

        Remove-StalePortAtlasPidFile
        $executable = Get-PowerShellExecutable
        $arguments = @(
            '-NoProfile',
            '-ExecutionPolicy', 'Bypass',
            '-File', ('"' + $serverPath + '"'),
            '-Port', [string]$Port
        )
        if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
            [Runtime.InteropServices.OSPlatform]::Windows
        )) {
            Start-Process `
                -FilePath $executable `
                -ArgumentList $arguments `
                -WindowStyle Hidden | Out-Null
        }
        else {
            Start-Process `
                -FilePath $executable `
                -ArgumentList $arguments | Out-Null
        }

        $ready = $false
        for ($attempt = 0; $attempt -lt 48; $attempt++) {
            Start-Sleep -Milliseconds 250
            if (Test-PortAtlasService `
                -BaseUrl $baseUrl `
                -ExpectedServerPath $serverPath `
                -ExpectedPort $Port
            ) {
                $ready = $true
                break
            }
        }

        if (-not $ready) {
            throw "Port Atlas did not start. Check $(Join-Path $sourceRoot ("server-{0}.log" -f $Port))."
        }
        if (-not $NoBrowser) {
            Open-PortAtlasPage -BaseUrl $baseUrl
        }
    }

    'stop' {
        $health = Get-PortAtlasVerifiedHealth `
            -BaseUrl $baseUrl `
            -ExpectedServerPath $serverPath `
            -ExpectedPort $Port
        if ($null -ne $health) {
            $serverProcess = Get-Process -Id ([int]$health.pid) -ErrorAction Stop
            try {
                try {
                    Invoke-RestMethod `
                        -Uri ($baseUrl + 'api/shutdown') `
                        -Method Post `
                        -TimeoutSec 2 | Out-Null
                }
                catch {
                }
                for ($attempt = 0; $attempt -lt 30; $attempt++) {
                    Start-Sleep -Milliseconds 100
                    $serverProcess.Refresh()
                    if ($serverProcess.HasExited) {
                        break
                    }
                }
                $serverProcess.Refresh()
                if (-not $serverProcess.HasExited) {
                    Stop-Process -Id $serverProcess.Id -Force
                }
            }
            finally {
                $serverProcess.Dispose()
            }
            Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
        }
        elseif (Test-PortAtlasPortOpen -Port $Port) {
            Write-Warning "Port $Port is occupied, but its service identity was not verified. No process was stopped."
        }
        Remove-StalePortAtlasPidFile
    }

    'status' {
        $health = Get-PortAtlasVerifiedHealth `
            -BaseUrl $baseUrl `
            -ExpectedServerPath $serverPath `
            -ExpectedPort $Port
        if ($null -ne $health) {
            [pscustomobject]@{
                Running = $true
                Url = $baseUrl
                Pid = $health.pid
                UptimeSeconds = $health.uptimeSeconds
                InstanceId = $health.instanceId
            }
        }
        else {
            [pscustomobject]@{
                Running = $false
                Url = $baseUrl
                Pid = $null
                UptimeSeconds = $null
                InstanceId = $null
            }
        }
    }
}
