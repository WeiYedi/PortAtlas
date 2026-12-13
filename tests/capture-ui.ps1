param(
    [string]$Url = 'http://127.0.0.1:18765/',
    [string]$Output = (Join-Path ([IO.Path]::GetTempPath()) 'port-atlas-dashboard.png'),
    [string]$Eval = '',
    [int]$Width = 1600,
    [int]$Height = 1100,
    [int]$DelayMs = 3000,
    [string]$WaitFor = '',
    [switch]$NoScreenshot
)

$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$projectPrefix = $projectRoot.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
$outputPath = [IO.Path]::GetFullPath($Output)
$pathComparison = if ([Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
    [Runtime.InteropServices.OSPlatform]::Windows
)) {
    [StringComparison]::OrdinalIgnoreCase
} else {
    [StringComparison]::Ordinal
}
if (
    -not $NoScreenshot -and
    (
        [string]::Equals($outputPath, $projectRoot, $pathComparison) -or
        $outputPath.StartsWith($projectPrefix, $pathComparison)
    )
) {
    throw 'Screenshot output must be outside the Port Atlas project directory.'
}

$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
if (-not (Test-Path -LiteralPath $chrome)) {
    throw 'Chrome was not found.'
}

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$listener.Start()
$debugPort = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
$listener.Stop()

$temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$profile = Join-Path $temporaryRoot ('port-atlas-chrome-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $profile -Force | Out-Null
$chromeProcess = Start-Process `
    -FilePath $chrome `
    -ArgumentList @(
        '--headless=new',
        '--disable-gpu',
        '--hide-scrollbars',
        '--no-first-run',
        '--remote-allow-origins=*',
        "--remote-debugging-port=$debugPort",
        ('--user-data-dir="' + $profile + '"'),
        "--window-size=$Width,$Height",
        'about:blank'
    ) `
    -WindowStyle Hidden `
    -PassThru

$webSocket = $null
try {
    $target = $null
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        Start-Sleep -Milliseconds 250
        try {
            $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$debugPort/json/list" -TimeoutSec 1
            $target = @($targets | Where-Object type -eq 'page' | Select-Object -First 1)
            if ($target.Count -gt 0) {
                $target = $target[0]
                break
            }
        }
        catch {
        }
    }

    if ($null -eq $target) {
        throw 'Chrome DevTools did not become ready.'
    }

    $webSocket = [System.Net.WebSockets.ClientWebSocket]::new()
    [void]$webSocket.ConnectAsync(
        [Uri]$target.webSocketDebuggerUrl,
        [Threading.CancellationToken]::None
    ).GetAwaiter().GetResult()

    $commandId = 0
    function Invoke-CdpCommand {
        param(
            [string]$Method,
            [hashtable]$Params = @{}
        )

        $script:commandId++
        $request = @{
            id = $script:commandId
            method = $Method
            params = $Params
        } | ConvertTo-Json -Depth 12 -Compress
        $requestBytes = [Text.Encoding]::UTF8.GetBytes($request)
        [void]$webSocket.SendAsync(
            [ArraySegment[byte]]::new($requestBytes),
            [System.Net.WebSockets.WebSocketMessageType]::Text,
            $true,
            [Threading.CancellationToken]::None
        ).GetAwaiter().GetResult()

        while ($true) {
            $stream = [IO.MemoryStream]::new()
            $buffer = [byte[]]::new(65536)
            do {
                $result = $webSocket.ReceiveAsync(
                    [ArraySegment[byte]]::new($buffer),
                    [Threading.CancellationToken]::None
                ).GetAwaiter().GetResult()
                $stream.Write($buffer, 0, $result.Count)
            } while (-not $result.EndOfMessage)

            $responseText = [Text.Encoding]::UTF8.GetString($stream.ToArray())
            $stream.Dispose()
            $response = $responseText | ConvertFrom-Json
            if ($response.id -eq $script:commandId) {
                if ($response.error) {
                    throw ("CDP {0} failed: {1}" -f $Method, $response.error.message)
                }
                return $response.result
            }
        }
    }

    Invoke-CdpCommand -Method 'Page.enable' | Out-Null
    Invoke-CdpCommand -Method 'Runtime.enable' | Out-Null
    Invoke-CdpCommand -Method 'Page.navigate' -Params @{ url = $Url } | Out-Null

    $ready = $false
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        Start-Sleep -Milliseconds 250
        $result = Invoke-CdpCommand -Method 'Runtime.evaluate' -Params @{
            expression = 'document.readyState'
            returnByValue = $true
        }
        if ($result.result.value -eq 'complete') {
            $ready = $true
            break
        }
    }
    if (-not $ready) {
        throw 'The page did not finish loading.'
    }

    Start-Sleep -Milliseconds $DelayMs
    if (-not [string]::IsNullOrWhiteSpace($WaitFor)) {
        $waitReady = $false
        for ($attempt = 0; $attempt -lt 60; $attempt++) {
            $result = Invoke-CdpCommand -Method 'Runtime.evaluate' -Params @{
                expression = $WaitFor
                returnByValue = $true
            }
            if ($result.result.value -eq $true) {
                $waitReady = $true
                break
            }
            Start-Sleep -Milliseconds 250
        }
        if (-not $waitReady) {
            throw "WaitFor expression did not become true: $WaitFor"
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Eval)) {
        $result = Invoke-CdpCommand -Method 'Runtime.evaluate' -Params @{
            expression = $Eval
            awaitPromise = $true
            returnByValue = $true
        }
        if ($result.exceptionDetails) {
            throw $result.exceptionDetails.text
        }
        if ($null -ne $result.result.value) {
            Write-Output ("EVAL_RESULT: " + ($result.result.value | ConvertTo-Json -Compress))
        }
        Start-Sleep -Milliseconds 500
    }

    if (-not $NoScreenshot) {
        $capture = Invoke-CdpCommand -Method 'Page.captureScreenshot' -Params @{
            format = 'png'
            fromSurface = $true
        }
        $outputDirectory = Split-Path -Parent $outputPath
        if ($outputDirectory) {
            New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
        }
        [IO.File]::WriteAllBytes($outputPath, [Convert]::FromBase64String($capture.data))
        Write-Output $outputPath
    }
}
finally {
    if ($null -ne $webSocket) {
        $webSocket.Dispose()
    }
    if ($null -ne $chromeProcess -and -not $chromeProcess.HasExited) {
        Stop-Process -Id $chromeProcess.Id -Force -ErrorAction SilentlyContinue
    }
    try {
        Get-CimInstance Win32_Process -Filter "Name = 'chrome.exe'" |
            Where-Object { [string]$_.CommandLine -like "*$profile*" } |
            ForEach-Object {
                Stop-Process -Id ([int]$_.ProcessId) -Force -ErrorAction SilentlyContinue
            }
    }
    catch {
    }
    if (
        $profile.StartsWith($temporaryRoot, $pathComparison) -and
        (Split-Path -Leaf $profile) -like 'port-atlas-chrome-*' -and
        (Test-Path -LiteralPath $profile)
    ) {
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            try {
                [IO.Directory]::Delete($profile, $true)
                break
            }
            catch {
                Start-Sleep -Milliseconds 100
            }
        }
    }
}
