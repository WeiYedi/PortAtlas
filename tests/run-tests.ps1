param(
    [string]$BaseUrl = ''
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourceRoot = Join-Path $projectRoot 'src'
$configRoot = Join-Path $projectRoot 'config'
Import-Module (Join-Path $sourceRoot 'PortAtlas.Rules.psm1') -Force
Import-Module (Join-Path $sourceRoot 'PortAtlas.History.psm1') -Force
Import-Module (Join-Path (Join-Path $projectRoot 'scripts') 'PortAtlas.Control.psm1') -Force

$failures = New-Object System.Collections.Generic.List[string]
$passed = 0

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if ($Condition) {
        $script:passed++
        return
    }
    $failures.Add($Message)
}

$portConfig = Get-Content (Join-Path $configRoot 'port-profiles.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$signalConfig = Get-Content (Join-Path $configRoot 'signal-rules.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$knownServices = Get-Content (Join-Path $configRoot 'known-services.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$aliases = Get-Content (Join-Path $configRoot 'app-aliases.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$signalCases = Get-Content (Join-Path (Join-Path $PSScriptRoot 'fixtures') 'signal-cases.json') -Raw -Encoding UTF8 | ConvertFrom-Json

$controlServerPath = Get-PortAtlasServerPath
$selfProcess = Get-Process -Id $PID
$fakeHealth = [pscustomobject]@{
    ok = $true
    service = 'port-atlas'
    pid = $PID
    port = 18765
    instanceId = ('a' * 32)
    serverPath = $controlServerPath
    processPath = [string]$selfProcess.Path
}
$selfProcess.Dispose()
Assert-True (
    -not (Test-PortAtlasIdentity `
        -Health $fakeHealth `
        -ExpectedServerPath $controlServerPath `
        -ExpectedPort 18765)
) 'A self-declared health response must not verify an unrelated PowerShell process'
Assert-True (
    -not (Test-PortAtlasIdentity `
        -Health ([pscustomobject]@{ service = 'port-atlas' }) `
        -ExpectedServerPath $controlServerPath `
        -ExpectedPort 18765)
) 'An incomplete health response must never verify a service'

foreach ($defaultName in @(
    'listenerPersistenceSeconds',
    'listenerCooldownMinutes',
    'surgeMinimumSamples',
    'surgeHistorySamples',
    'surgeMinimumMedian',
    'surgeMinimumEndpoints',
    'surgeHighEndpoints',
    'surgeCooldownMinutes',
    'privilegedPortMax',
    'dynamicPortStart'
)) {
    $defaultValue = Get-ConfigProperty -Object $signalConfig.defaults -Name $defaultName
    Assert-True ($null -ne $defaultValue) "Missing signal rule default: $defaultName"
}

Assert-True (
    $signalConfig.defaultThreshold -in @('precision', 'balanced', 'recall')
) 'Default observation threshold is invalid'
foreach ($thresholdName in @('precision', 'balanced', 'recall')) {
    $thresholdPolicy = Get-ConfigProperty -Object $signalConfig.thresholds -Name $thresholdName
    Assert-True ($null -ne $thresholdPolicy) "Missing observation threshold: $thresholdName"
    if ($null -ne $thresholdPolicy) {
        Assert-True (
            [int]$thresholdPolicy.showScore -lt [int]$thresholdPolicy.highScore
        ) "Threshold score ordering is invalid for $thresholdName"
    }
}
foreach ($className in @('developer', 'remoteAdmin', 'peerToPeer', 'database', 'container', 'server')) {
    Assert-True (
        @(Get-ConfigProperty -Object $signalConfig.processClasses -Name $className).Count -gt 0
    ) "Missing signal process class: $className"
}
Assert-True (
    @($aliases.normalization.stripExtensions).Count -gt 0 -and
    @($aliases.softwareFamilies).Count -gt 0
) 'Application identity normalization configuration is incomplete'
$aliasPropertyCount = (
    @($aliases.common.PSObject.Properties).Count +
    @($aliases.windows.PSObject.Properties).Count +
    @($aliases.linux.PSObject.Properties).Count +
    @($aliases.macos.PSObject.Properties).Count
)
Assert-True ($aliasPropertyCount -ge 2000) 'Application alias catalog is unexpectedly small'
Assert-True (@($aliases.softwareFamilies).Count -ge 80) 'Software-family catalog is unexpectedly small'
$detectedPlatform = Get-PortAtlasPlatform
Assert-True ($detectedPlatform -in @('windows', 'linux', 'macos', 'generic')) "Unexpected platform: $detectedPlatform"
$originalPlatformOverride = $env:PORT_ATLAS_PLATFORM
try {
    foreach ($override in @('windows', 'linux', 'macos', 'generic')) {
        $env:PORT_ATLAS_PLATFORM = $override
        Assert-True ((Get-PortAtlasPlatform) -eq $override) "Platform override failed for $override"
    }
}
finally {
    $env:PORT_ATLAS_PLATFORM = $originalPlatformOverride
}

foreach ($profileName in @('windows', 'linux', 'macos', 'generic')) {
    $profile = Get-ConfigProperty -Object $portConfig.profiles -Name $profileName
    Assert-True ($null -ne $profile) "Missing port profile: $profileName"
    if ($null -ne $profile) {
        $validation = Test-PortProfile -Ranges $profile.ranges
        Assert-True $validation.IsValid "Port profile $profileName is not contiguous: $($validation.Errors -join '; ')"
    }

    $rules = Get-ConfigProperty -Object $signalConfig.profiles -Name $profileName
    Assert-True ($null -ne $rules) "Missing signal rule profile: $profileName"
    if ($null -ne $rules) {
        Assert-True (@($rules.systemProcesses).Count -gt 0) "No system processes configured for $profileName"
        Assert-True (@($rules.browserProcesses).Count -gt 0) "No browser processes configured for $profileName"
    }

    $aliasGroup = Get-ConfigProperty -Object $aliases -Name $profileName
    Assert-True ($null -ne $aliasGroup) "Missing application alias profile: $profileName"
}

foreach ($property in $knownServices.services.PSObject.Properties) {
    $port = 0
    Assert-True ([int]::TryParse($property.Name, [ref]$port) -and $port -ge 0 -and $port -le 65535) "Invalid known-service port: $($property.Name)"
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$property.Value)) "Empty known-service name for port $($property.Name)"
}

$windowsRows = Convert-NetstatOutput -Lines (Get-Content (Join-Path (Join-Path $PSScriptRoot 'fixtures') 'windows-netstat.txt'))
Assert-True ($windowsRows.Count -eq 5) "Windows netstat fixture expected 5 rows, found $($windowsRows.Count)"
Assert-True ($windowsRows[0].Port -eq 135 -and $windowsRows[0].State -eq 'LISTENING') 'Windows netstat LISTENING parse failed'
Assert-True ($windowsRows[2].LocalAddress -eq '::' -and $windowsRows[2].Port -eq 7680) 'Windows IPv6 parse failed'
Assert-True ($windowsRows[3].Protocol -eq 'UDP' -and $windowsRows[3].State -eq 'OPEN') 'Windows UDP parse failed'

$linuxRows = Convert-SsOutput -Lines (Get-Content (Join-Path (Join-Path $PSScriptRoot 'fixtures') 'linux-ss.txt'))
Assert-True ($linuxRows.Count -eq 4) "Linux ss fixture expected 4 rows, found $($linuxRows.Count)"
Assert-True ($linuxRows[0].ProcessNameHint -eq 'sshd' -and $linuxRows[0].ProcessId -eq 812) 'Linux process parse failed'
Assert-True ($linuxRows[1].State -eq 'ESTABLISHED' -and $linuxRows[1].Port -eq 54321) 'Linux established state parse failed'
Assert-True ($linuxRows[2].Protocol -eq 'UDP' -and $linuxRows[2].State -eq 'OPEN') 'Linux UDP parse failed'
Assert-True ($linuxRows[3].LocalAddress -eq '::' -and $linuxRows[3].Port -eq 443) 'Linux IPv6 parse failed'

$macRows = Convert-LsofOutput -Lines (Get-Content (Join-Path (Join-Path $PSScriptRoot 'fixtures') 'macos-lsof.txt'))
Assert-True ($macRows.Count -eq 4) "macOS lsof fixture expected 4 rows, found $($macRows.Count)"
Assert-True ($macRows[0].ProcessNameHint -eq 'sshd' -and $macRows[0].State -eq 'LISTENING') 'macOS listener parse failed'
Assert-True ($macRows[1].RemoteAddress -eq '203.0.113.10' -and $macRows[1].RemotePort -eq 443) 'macOS remote endpoint parse failed'
Assert-True ($macRows[2].Protocol -eq 'UDP' -and $macRows[2].State -eq 'OPEN') 'macOS UDP parse failed'

$lsofMissingProcessName = Convert-LsofOutput -Lines @(
    'p100',
    'cstale-process',
    'P4',
    'n127.0.0.1:1',
    'p200',
    'P4',
    'n127.0.0.1:2'
)
Assert-True (
    $lsofMissingProcessName[-1].ProcessId -eq 200 -and
    [string]::IsNullOrEmpty($lsofMissingProcessName[-1].ProcessNameHint)
) 'macOS process names must not leak across PID blocks'

function New-TestProcess {
    param(
        [string]$Name,
        [string]$Application,
        [int]$ProcessId = 1001
    )

    return [pscustomobject]@{
        ProcessId = $ProcessId
        ProcessName = $Name
        Application = $Application
    }
}

function New-TestListener {
    param(
        [int]$Port,
        [string]$Protocol = 'TCP',
        [string]$Address = '0.0.0.0'
    )

    return [pscustomobject]@{
        Port = $Port
        Protocol = $Protocol
        LocalAddress = $Address
        RemoteAddress = '0.0.0.0'
        RemotePort = 0
        State = $(if ($Protocol -eq 'UDP') { 'OPEN' } else { 'LISTENING' })
    }
}

$udpListener = New-TestListener 5353 'UDP' '0.0.0.0'
$udpClient = [pscustomobject]@{
    Protocol = 'UDP'
    LocalAddress = '0.0.0.0'
    Port = 5353
    RemoteAddress = '203.0.113.10'
    RemotePort = 443
    State = 'OPEN'
}
Assert-True (Test-PortAtlasListener -Connection $udpListener) 'UDP listeners should be recognized'
Assert-True (-not (Test-PortAtlasListener -Connection $udpClient)) 'Connected UDP clients should not be counted as listeners'

function Test-Assessment {
    param(
        [string]$ProfileName,
        [object]$ProcessInfo,
        [object]$Listener,
        [bool]$ExpectedShow,
        [string]$ExpectedSeverity = ''
    )

    $rules = Get-ConfigProperty -Object $signalConfig.profiles -Name $ProfileName
    $result = Get-ListenerAssessment `
        -Listener $Listener `
        -ProcessInfo $ProcessInfo `
        -RuleProfile $rules `
        -Defaults $signalConfig.defaults `
        -KnownServices $knownServices `
        -SignalRules $signalConfig `
        -ObservationPolicy (Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name 'balanced')
    Assert-True ($result.ShouldShow -eq $ExpectedShow) "Assessment show mismatch for $ProfileName $($Listener.Protocol):$($Listener.Port)"
    if ($ExpectedSeverity) {
        Assert-True ($result.Severity -eq $ExpectedSeverity) "Assessment severity mismatch for $ProfileName $($Listener.Protocol):$($Listener.Port)"
    }
}

Test-Assessment 'windows' (New-TestProcess 'svchost' 'Windows 服务宿主') (New-TestListener 445 'TCP' '127.0.0.1') $false
Test-Assessment 'windows' (New-TestProcess 'chrome' 'Google Chrome') (New-TestListener 59000 'UDP' '0.0.0.0') $false
Test-Assessment 'windows' (New-TestProcess 'svchost' 'Windows 服务宿主') (New-TestListener 59001 'UDP' '0.0.0.0') $false
Test-Assessment 'windows' (New-TestProcess 'powershell' 'Windows PowerShell') (New-TestListener 48123 'TCP' '0.0.0.0') $true 'notice'
Test-Assessment 'windows' (New-TestProcess 'mystery.exe' '未知应用') (New-TestListener 48124 'TCP' '0.0.0.0') $true 'high'
Test-Assessment 'windows' (New-TestProcess 'mystery.exe' '未知应用') (New-TestListener 80 'TCP' '0.0.0.0') $true 'high'
Test-Assessment 'linux' (New-TestProcess 'sshd' 'OpenSSH Server') (New-TestListener 22 'TCP' '0.0.0.0') $false
Test-Assessment 'linux' (New-TestProcess 'firefox' 'Mozilla Firefox') (New-TestListener 59000 'UDP' '0.0.0.0') $false
Test-Assessment 'linux' (New-TestProcess 'customd' '未知应用') (New-TestListener 49160 'TCP' '[::]') $true 'high'
Test-Assessment 'linux' (New-TestProcess 'python3' 'Python') (New-TestListener 8000 'TCP' '0.0.0.0') $true 'notice'
Test-Assessment 'macos' (New-TestProcess 'launchd' 'launchd') (New-TestListener 49160 'UDP' '[::]') $false
Test-Assessment 'macos' (New-TestProcess 'Safari' 'Safari') (New-TestListener 59001 'UDP' '0.0.0.0') $false
Test-Assessment 'macos' (New-TestProcess 'mystery' '未知应用') (New-TestListener 443 'TCP' '0.0.0.0') $true 'high'

$aliasResult = Get-FriendlyApplicationName `
    -ProcessName 'python' `
    -Description '' `
    -ProductName '' `
    -Aliases $aliases
Assert-True ($aliasResult -eq 'Python') 'Common application alias lookup failed'
$emptyAliasResult = Get-FriendlyApplicationName `
    -ProcessName '' `
    -Description '' `
    -ProductName '' `
    -Aliases $aliases
Assert-True ($emptyAliasResult -eq '未知应用') 'Empty process names should resolve to the unknown application'

$familyIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'python3.11.exe' `
    -Description '' `
    -ProductName '' `
    -CompanyName '' `
    -Aliases $aliases
Assert-True (
    $familyIdentity.Name -eq 'Python' -and $familyIdentity.Confidence -eq 'high'
) 'Versioned runtime names should resolve through software-family matching'

$productIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'vendor-helper' `
    -Description '' `
    -ProductName 'Microsoft Edge' `
    -CompanyName 'Microsoft Corporation' `
    -Aliases $aliases
Assert-True ($productIdentity.Name -eq 'Microsoft Edge') 'Product metadata fallback failed'

$pathIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'C:\Program Files\Google\Chrome\Application\chrome.exe' `
    -Description '' `
    -ProductName '' `
    -CompanyName '' `
    -Aliases $aliases
Assert-True ($pathIdentity.Name -eq 'Google Chrome') 'Executable path normalization failed'
$helperIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'chrome-helper.exe' `
    -Description '' `
    -ProductName '' `
    -CompanyName '' `
    -Aliases $aliases
Assert-True ($helperIdentity.Name -eq 'Google Chrome') 'Helper executable suffix normalization failed'
$missingIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'PID 999999' `
    -Description '' `
    -ProductName '' `
    -CompanyName '' `
    -Aliases $aliases
Assert-True ($missingIdentity.Name -eq '未知应用' -and $missingIdentity.Confidence -eq 'none') 'Placeholder PIDs must remain unknown'
$sourcedAliasIdentity = Resolve-ApplicationIdentity `
    -ProcessName 'brave' `
    -Description '' `
    -ProductName '' `
    -CompanyName '' `
    -Aliases $aliases
Assert-True (
    $sourcedAliasIdentity.Name -eq 'Brave Browser' -and
    $sourcedAliasIdentity.Source -eq 'alias'
) 'Expanded catalog alias lookup failed'

$historyTestRoot = Join-Path ([IO.Path]::GetTempPath()) ('port-atlas-history-' + [Guid]::NewGuid().ToString('N'))
$historyTestFile = Join-Path $historyTestRoot 'application-port-history.json'
try {
    $pathA = Get-PortAtlasHistoryPaths -ProjectRoot (Join-Path ([IO.Path]::GetTempPath()) 'port-atlas-location-a')
    $pathB = Get-PortAtlasHistoryPaths -ProjectRoot (Join-Path ([IO.Path]::GetTempPath()) 'port-atlas-location-b')
    Assert-True (
        $pathA.Folder -ne $pathB.Folder -and
        $pathA.File -ne $pathB.File -and
        $pathA.File.StartsWith($pathA.Folder, [StringComparison]::OrdinalIgnoreCase)
    ) 'Port-history paths must follow the current project root'
    $history = New-PortAtlasHistory -Enabled $true
    $historyProcess = [pscustomobject]@{
        Application = 'History Test App'
        ProcessName = 'history-test'
        NormalizedProcessName = 'history-test'
        IdentitySource = 'alias'
        IdentityConfidence = 'high'
        ExecutablePath = 'C:\HistoryTest\history-test.exe'
    }
    $historyKey = Get-ApplicationHistoryKey -PlatformName 'windows' -ProcessInfo $historyProcess
    $historyListener = New-TestListener 41000 'TCP' '0.0.0.0'
    $newContext = Get-ApplicationPortHistoryContext `
        -History $history `
        -ApplicationKey $historyKey `
        -PortNumber 41000 `
        -Protocol 'TCP'
    Assert-True (
        $newContext.Enabled -and $newContext.IsNewApplication -and $newContext.IsNewGlobalPort
    ) 'A new application should be identified from empty port history'
    Add-ApplicationPortObservation `
        -History $history `
        -ApplicationKey $historyKey `
        -ProcessInfo $historyProcess `
        -Listener $historyListener | Out-Null
    Add-ApplicationPortObservation `
        -History $history `
        -ApplicationKey $historyKey `
        -ProcessInfo $historyProcess `
        -Listener $historyListener | Out-Null
    $knownContext = Get-ApplicationPortHistoryContext `
        -History $history `
        -ApplicationKey $historyKey `
        -PortNumber 41000 `
        -Protocol 'TCP'
    Assert-True (
        -not $knownContext.IsNewApplication -and
        -not $knownContext.IsUncommonApplicationPort
    ) 'A previously observed application port should be recognized'
    $uncommonContext = Get-ApplicationPortHistoryContext `
        -History $history `
        -ApplicationKey $historyKey `
        -PortNumber 41001 `
        -Protocol 'TCP'
    Assert-True (
        $uncommonContext.IsUncommonApplicationPort -and
        $uncommonContext.IsNewGlobalPort
    ) 'A previously unseen application port should raise novelty context'
    Write-PortAtlasHistory -History $history -Path $historyTestFile
    $loadedHistory = Read-PortAtlasHistory -Path $historyTestFile
    Assert-True (
        $loadedHistory.enabled -and
        $loadedHistory.applications.ContainsKey($historyKey) -and
        $loadedHistory.applications[$historyKey].ports.ContainsKey('TCP:41000')
    ) 'Port history did not survive an atomic write and reload'
}
finally {
    $resolvedHistoryTestRoot = [IO.Path]::GetFullPath($historyTestRoot)
    $tempPrefix = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if (
        $resolvedHistoryTestRoot.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $resolvedHistoryTestRoot)
    ) {
        [IO.Directory]::Delete($resolvedHistoryTestRoot, $true)
    }
}

$developerClasses = @(Test-ProcessClass `
    -ProcessName 'python3.11' `
    -ApplicationName 'Python' `
    -ProcessClasses $signalConfig.processClasses)
Assert-True ($developerClasses -contains 'developer') 'Versioned developer runtimes should be classified'
$chromeClasses = @(Test-ProcessClass `
    -ProcessName 'google-chrome' `
    -ApplicationName 'Google Chrome' `
    -ProcessClasses $signalConfig.processClasses)
Assert-True ($chromeClasses -notcontains 'developer') 'Short process-class tokens must not match inside unrelated names'
Assert-True (
    Test-TrustedSystemPath `
        -ExecutablePath 'C:\Windows\System32\svchost.exe' `
        -PlatformName 'windows' `
        -TrustedSystemPaths $signalConfig.trustedSystemPaths
) 'A Windows system binary path should be trusted'
Assert-True (
    -not (Test-TrustedSystemPath `
        -ExecutablePath 'C:\Users\Public\svchost.exe' `
        -PlatformName 'windows' `
        -TrustedSystemPaths $signalConfig.trustedSystemPaths)
) 'A system-like binary outside trusted directories must be rejected'

foreach ($thresholdName in @('precision', 'balanced', 'recall')) {
    $policy = Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name $thresholdName
    $truePositive = 0
    $falsePositive = 0
    $trueNegative = 0
    $falseNegative = 0
    foreach ($case in $signalCases.cases) {
        $ruleProfile = Get-ConfigProperty -Object $signalConfig.profiles -Name $case.platform
        $processInfo = [pscustomobject]@{
            ProcessId = 2001
            ProcessName = [string]$case.process.name
            Application = [string]$case.process.application
            IdentitySource = 'alias'
            IdentityConfidence = [string]$case.process.confidence
            NormalizedProcessName = ([string]$case.process.name).ToLowerInvariant()
            ExecutablePath = [string](Get-ConfigProperty -Object $case.process -Name 'executablePath')
        }
        $listener = [pscustomobject]@{
            Port = [int]$case.listener.port
            Protocol = [string]$case.listener.protocol
            LocalAddress = [string]$case.listener.address
            RemoteAddress = '0.0.0.0'
            RemotePort = 0
            State = $(if ($case.listener.protocol -eq 'UDP') { 'OPEN' } else { 'LISTENING' })
        }
        $assessment = Get-ListenerAssessment `
            -Listener $listener `
            -ProcessInfo $processInfo `
            -RuleProfile $ruleProfile `
            -Defaults $signalConfig.defaults `
            -KnownServices $knownServices `
            -SignalRules $signalConfig `
            -ObservationPolicy $policy
        if ($case.expected -and $assessment.ShouldShow) { $truePositive++ }
        elseif (-not $case.expected -and $assessment.ShouldShow) { $falsePositive++ }
        elseif (-not $case.expected -and -not $assessment.ShouldShow) { $trueNegative++ }
        else { $falseNegative++ }
    }
    $precision = if ($truePositive + $falsePositive -gt 0) {
        $truePositive / ($truePositive + $falsePositive)
    }
    else {
        1
    }
    $recall = if ($truePositive + $falseNegative -gt 0) {
        $truePositive / ($truePositive + $falseNegative)
    }
    else {
        1
    }
    $accuracy = ($truePositive + $trueNegative) / $signalCases.cases.Count
    $f1 = if ($precision + $recall -gt 0) { 2 * $precision * $recall / ($precision + $recall) } else { 0 }
    Write-Host (
        "SIGNALS {0}: accuracy={1:P1} precision={2:P1} recall={3:P1} F1={4:P1} TP={5} FP={6} TN={7} FN={8}" -f
        $thresholdName, $accuracy, $precision, $recall, $f1,
        $truePositive, $falsePositive, $trueNegative, $falseNegative
    )
    $qualityGates = @{
        precision = @{ Accuracy = 0.82; Precision = 0.85; Recall = 0.75; F1 = 0.82 }
        balanced = @{ Accuracy = 0.90; Precision = 0.90; Recall = 0.90; F1 = 0.90 }
        recall = @{ Accuracy = 0.82; Precision = 0.75; Recall = 0.95; F1 = 0.85 }
    }
    $gate = $qualityGates[$thresholdName]
    Assert-True ($accuracy -ge $gate.Accuracy) "Signal accuracy is too low for $thresholdName"
    Assert-True ($precision -ge $gate.Precision) "Signal precision is too low for $thresholdName"
    Assert-True ($recall -ge $gate.Recall) "Signal recall is too low for $thresholdName"
    Assert-True ($f1 -ge $gate.F1) "Signal F1 is too low for $thresholdName"
}

$spoofedSystemProcess = [pscustomobject]@{
    ProcessId = 2002
    ProcessName = 'svchost'
    Application = 'Windows 服务宿主'
    IdentitySource = 'alias'
    IdentityConfidence = 'high'
    NormalizedProcessName = 'svchost'
    ExecutablePath = 'C:\Users\Public\svchost.exe'
}
$spoofedSystemListener = New-TestListener 445 'TCP' '0.0.0.0'
$spoofedAssessment = Get-ListenerAssessment `
    -Listener $spoofedSystemListener `
    -ProcessInfo $spoofedSystemProcess `
    -RuleProfile (Get-ConfigProperty -Object $signalConfig.profiles -Name 'windows') `
    -Defaults $signalConfig.defaults `
    -KnownServices $knownServices `
    -SignalRules $signalConfig `
    -ObservationPolicy (Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name 'balanced')
Assert-True (
    $spoofedAssessment.ShouldShow -and $spoofedAssessment.RuleCode -eq 'system_process_impersonation'
) 'A system-like process outside trusted paths must be treated as an impersonation risk'

$rapidChurnProcess = New-TestProcess 'powershell' 'PowerShell'
$rapidChurnListener = New-TestListener 49170 'TCP' '0.0.0.0'
$rapidChurnContext = [pscustomobject]@{
    Enabled = $true
    IsNewApplication = $false
    IsUncommonApplicationPort = $false
    IsNewGlobalPort = $false
    RecentListenerPortCount = 4
}
$rapidChurnAssessment = Get-ListenerAssessment `
    -Listener $rapidChurnListener `
    -ProcessInfo $rapidChurnProcess `
    -RuleProfile (Get-ConfigProperty -Object $signalConfig.profiles -Name 'windows') `
    -Defaults $signalConfig.defaults `
    -KnownServices $knownServices `
    -SignalRules $signalConfig `
    -ObservationPolicy (Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name 'balanced') `
    -HistoryContext $rapidChurnContext
Assert-True (
    $rapidChurnAssessment.RiskCodes -contains 'history_rapid_port_churn'
) 'Rapid recent listener-port churn should affect signal scoring'

$newHistoryApplicationContext = [pscustomobject]@{
    Enabled = $true
    IsNewApplication = $true
    IsUncommonApplicationPort = $false
    IsNewGlobalPort = $true
    RecentListenerPortCount = 1
}
$newHistoryAssessment = Get-ListenerAssessment `
    -Listener (New-TestListener 49171 'TCP' '0.0.0.0') `
    -ProcessInfo (New-TestProcess 'powershell' 'PowerShell') `
    -RuleProfile (Get-ConfigProperty -Object $signalConfig.profiles -Name 'windows') `
    -Defaults $signalConfig.defaults `
    -KnownServices $knownServices `
    -SignalRules $signalConfig `
    -ObservationPolicy (Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name 'balanced') `
    -HistoryContext $newHistoryApplicationContext
Assert-True (
    $newHistoryAssessment.RiskCodes -contains 'history_new_application' -and
    $newHistoryAssessment.RiskCodes -contains 'history_new_global_port'
) 'New applications and ports should contribute history evidence to signal scoring'

$surgePolicy = Get-ObservationPolicy -Thresholds $signalConfig.thresholds -Name 'recall'
$surgeAssessment = Get-SurgeAssessment `
    -EndpointCount 240 `
    -Median 40 `
    -SampleCount 20 `
    -HistoryCount 12 `
    -Defaults $signalConfig.defaults `
    -ObservationPolicy $surgePolicy
Assert-True (
    $surgeAssessment.Candidate -and $surgeAssessment.Score -ge $surgePolicy.ShowScore
) 'A sustained endpoint surge should pass the high-coverage candidate threshold'

function Invoke-RawHttpRequest {
    param(
        [int]$TcpPort,
        [string]$Method,
        [string]$Path,
        [string]$HostHeader,
        [hashtable]$Headers = @{}
    )

    $tcpClient = [System.Net.Sockets.TcpClient]::new()
    try {
        $tcpClient.Connect('127.0.0.1', $TcpPort)
        $stream = $tcpClient.GetStream()
        $requestText = "{0} {1} HTTP/1.1`r`nHost: {2}`r`nConnection: close`r`n" -f (
            $Method,
            $Path,
            $HostHeader
        )
        foreach ($headerName in $Headers.Keys) {
            $requestText += "{0}: {1}`r`n" -f $headerName, $Headers[$headerName]
        }
        $requestText += "`r`n"
        $requestBytes = [Text.Encoding]::ASCII.GetBytes($requestText)
        $stream.Write($requestBytes, 0, $requestBytes.Length)
        $stream.Flush()

        $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII)
        $responseText = $reader.ReadToEnd()
        $statusLine = ($responseText -split "`r`n", 2)[0]
        $statusCode = [int](($statusLine -split ' ')[1])
        return [pscustomobject]@{
            StatusCode = $statusCode
            Body = $responseText
        }
    }
    finally {
        $tcpClient.Close()
    }
}

if (-not [string]::IsNullOrWhiteSpace($BaseUrl)) {
    $baseUri = [Uri]$BaseUrl
    $health = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + '/api/health') -TimeoutSec 10
    Assert-True ($health.ok -and $health.service -eq 'port-atlas') 'Live health check failed'
    Assert-True ($health.port -eq $baseUri.Port) 'Live health check reported the wrong port'
    Assert-True (
        [string]$health.serverPath -eq $controlServerPath
    ) 'Live health check reported an unexpected server path'
    Assert-True (
        [string]$health.instanceId -match '^[0-9a-fA-F]{32}$'
    ) 'Live health check is missing its instance identity'
    Assert-True (
        Test-PortAtlasService `
            -BaseUrl $BaseUrl `
            -ExpectedServerPath $controlServerPath `
            -ExpectedPort $baseUri.Port
    ) 'The live service failed command-line identity validation'

    $snapshot = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
        -Method Post `
        -TimeoutSec 30
    Assert-True ($snapshot.ok -eq $true) 'Live snapshot request failed'
    Assert-True ($snapshot.buckets.Count -eq 12) 'Live snapshot must contain 12 port ranges'
    Assert-True ($snapshot.buckets[0].Start -eq 0 -and $snapshot.buckets[-1].End -eq 65535) 'Live ranges do not cover the full port space'
    Assert-True ($null -ne $snapshot.summary.portProfile) 'Live snapshot is missing its platform profile'
    Assert-True ($snapshot.sampleIntervalSeconds -eq 5) 'Live sampling interval should be five seconds'
    Assert-True (@($snapshot.buckets[0].Ports).Count -eq 0) 'Live snapshot should not eagerly include port details'
    $bucketDetail = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/bucket?id=1') `
        -Method Post `
        -TimeoutSec 30
    Assert-True (
        $bucketDetail.ok -and $bucketDetail.bucketId -eq 1 -and $null -ne $bucketDetail.ports
    ) 'On-demand bucket detail request failed'
    $expectedHistoryFolder = [IO.Path]::GetFullPath((Join-Path $projectRoot 'runtime-data'))
    Assert-True (
        [IO.Path]::GetFullPath([string]$snapshot.summary.historyFolder) -eq $expectedHistoryFolder
    ) 'Live snapshot reported an unexpected port-history folder'
    Assert-True (
        [string]$snapshot.summary.historyFile -like '*application-port-history.json'
    ) 'Live snapshot is missing the port-history file path'
    if ($snapshot.summary.historyEnabled) {
        Assert-True (
            Test-Path -LiteralPath ([string]$snapshot.summary.historyFile) -PathType Leaf
        ) 'Enabled port history file was not created'
    }

    $rapidSnapshot = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
        -Method Post `
        -TimeoutSec 30
    Assert-True (
        $rapidSnapshot.sampleCount -eq $snapshot.sampleCount
    ) 'Rapid snapshot requests should reuse the same sample'

    $page = Invoke-WebRequest -Uri $BaseUrl -TimeoutSec 10
    Assert-True ([int]$page.StatusCode -eq 200) 'Dashboard HTML request failed'
    Assert-True (
        [string]$page.Headers['Content-Security-Policy'] -match "frame-ancestors 'none'"
    ) 'Dashboard response is missing the CSP header'

    $thresholdChange = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/threshold?value=recall') `
        -Method Post `
        -TimeoutSec 10
    Assert-True (
        $thresholdChange.ok -and $thresholdChange.threshold -eq 'recall'
    ) 'Changing the observation threshold failed'
    $recallSnapshot = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
        -Method Post `
        -TimeoutSec 30
    Assert-True (
        $recallSnapshot.summary.threshold -eq 'recall'
    ) 'Snapshot did not apply the selected observation threshold'
    Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/threshold?value=balanced') `
        -Method Post `
        -TimeoutSec 10 | Out-Null

    $forbidden = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'GET' `
        -Path '/api/health' `
        -HostHeader 'example.com'
    Assert-True ($forbidden.StatusCode -eq 403) 'Non-loopback Host headers must be rejected'

    $rejectedReadState = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'GET' `
        -Path '/api/snapshot' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($rejectedReadState.StatusCode -eq 405) 'Snapshot sampling must require POST'

    $crossSite = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'POST' `
        -Path '/api/snapshot' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port) `
        -Headers @{
            Origin = 'https://example.com'
            'Sec-Fetch-Site' = 'cross-site'
        }
    Assert-True ($crossSite.StatusCode -eq 403) 'Cross-site snapshot requests must be rejected'

    $rejectedThresholdRead = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'GET' `
        -Path '/api/threshold?value=recall' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($rejectedThresholdRead.StatusCode -eq 405) 'Threshold changes must require POST'
    $invalidThreshold = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'POST' `
        -Path '/api/threshold?value=unsafe' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($invalidThreshold.StatusCode -eq 400) 'Unknown observation thresholds must be rejected'
    $rejectedHistoryRead = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'GET' `
        -Path '/api/history?enabled=false' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($rejectedHistoryRead.StatusCode -eq 405) 'History changes must require POST'
    $invalidHistorySetting = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'POST' `
        -Path '/api/history?enabled=invalid' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($invalidHistorySetting.StatusCode -eq 400) 'Invalid history settings must be rejected'

    $oversizedClient = [System.Net.Sockets.TcpClient]::new()
    try {
        $oversizedClient.Connect('127.0.0.1', $baseUri.Port)
        $oversizedStream = $oversizedClient.GetStream()
        $oversizedRequest = [Text.Encoding]::ASCII.GetBytes(
            "GET /$('a' * 5000) HTTP/1.1`r`nHost: 127.0.0.1:$($baseUri.Port)`r`n`r`n"
        )
        $oversizedStream.Write($oversizedRequest, 0, $oversizedRequest.Length)
        $oversizedStream.Flush()
        $oversizedReader = [IO.StreamReader]::new($oversizedStream, [Text.Encoding]::ASCII)
        [void]$oversizedReader.ReadToEnd()
    }
    finally {
        $oversizedClient.Close()
    }
    $healthAfterOversized = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/health') `
        -TimeoutSec 10
    Assert-True ($healthAfterOversized.ok -eq $true) 'Server did not recover from an oversized request line'

    $slowClient = [System.Net.Sockets.TcpClient]::new()
    try {
        $slowClient.Connect('127.0.0.1', $baseUri.Port)
        Start-Sleep -Milliseconds 1200
    }
    finally {
        $slowClient.Close()
    }
    $healthAfterSlowClient = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/health') `
        -TimeoutSec 10
    Assert-True ($healthAfterSlowClient.ok -eq $true) 'Server did not recover from a slow client'

    $rejectedReset = Invoke-RawHttpRequest `
        -TcpPort $baseUri.Port `
        -Method 'GET' `
        -Path '/api/new-session' `
        -HostHeader ("127.0.0.1:{0}" -f $baseUri.Port)
    Assert-True ($rejectedReset.StatusCode -eq 405) 'Session reset must require POST'

    $resetResponse = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/new-session') `
        -Method Post `
        -TimeoutSec 10
    Assert-True ($resetResponse.ok -eq $true) 'Live session reset failed'

    $abortedClient = [System.Net.Sockets.TcpClient]::new()
    try {
        $abortedClient.Connect('127.0.0.1', $baseUri.Port)
        $abortedStream = $abortedClient.GetStream()
        $abortedRequest = [Text.Encoding]::ASCII.GetBytes(
            "POST /api/snapshot HTTP/1.1`r`nHost: 127.0.0.1:$($baseUri.Port)`r`nConnection: close`r`n`r`n"
        )
        $abortedStream.Write($abortedRequest, 0, $abortedRequest.Length)
        $abortedStream.Flush()
    }
    finally {
        $abortedClient.Client.LingerState = [System.Net.Sockets.LingerOption]::new($true, 0)
        $abortedClient.Close()
    }
    Start-Sleep -Milliseconds 500
    $healthAfterAbort = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd('/') + '/api/health') -TimeoutSec 10
    Assert-True ($healthAfterAbort.ok -eq $true) 'Server did not survive an aborted client request'
    $freshSnapshot = Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
        -Method Post `
        -TimeoutSec 30
    Assert-True (
        $freshSnapshot.sampleCount -eq 1
    ) 'A new observation session should restart its sample and rate baseline'

    $signalListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
    try {
        $signalListener.Start()
        $signalPort = ([System.Net.IPEndPoint]$signalListener.LocalEndpoint).Port
        Start-Sleep -Milliseconds 2200
        Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
            -Method Post `
            -TimeoutSec 30 | Out-Null
        Start-Sleep -Milliseconds 2200
        $signalSnapshot = Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
            -Method Post `
            -TimeoutSec 30
        $signalAlert = @(
            $signalSnapshot.alerts |
                Where-Object Port -eq $signalPort |
                Select-Object -First 1
        )
        Assert-True ($signalAlert.Count -eq 1) 'A persistent external listener should produce a related-endpoint signal'
        Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/threshold?value=precision') `
            -Method Post `
            -TimeoutSec 10 | Out-Null
        $precisionSnapshot = Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
            -Method Post `
            -TimeoutSec 30
        Assert-True (
            @($precisionSnapshot.alerts | Where-Object Port -eq $signalPort).Count -eq 0
        ) 'The low-noise threshold should hide a borderline known-listener signal'
        Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/threshold?value=balanced') `
            -Method Post `
            -TimeoutSec 10 | Out-Null
        $balancedSnapshot = Invoke-RestMethod `
            -Uri ($BaseUrl.TrimEnd('/') + '/api/snapshot') `
            -Method Post `
            -TimeoutSec 30
        Assert-True (
            @($balancedSnapshot.alerts | Where-Object Port -eq $signalPort).Count -eq 1
        ) 'The balanced threshold should restore the retained candidate signal'
    }
    finally {
        $signalListener.Stop()
    }
    Invoke-RestMethod `
        -Uri ($BaseUrl.TrimEnd('/') + '/api/new-session') `
        -Method Post `
        -TimeoutSec 10 | Out-Null
}

if ($failures.Count -gt 0) {
    Write-Host "FAILED: $($failures.Count) assertion(s), $passed passed." -ForegroundColor Red
    $failures | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
    exit 1
}

Write-Host "PASS: $passed assertions." -ForegroundColor Green
