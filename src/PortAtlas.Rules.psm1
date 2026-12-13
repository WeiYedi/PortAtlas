Set-StrictMode -Version 2.0

function Get-PortAtlasPlatform {
    if ($env:PORT_ATLAS_PLATFORM -in @('windows', 'linux', 'macos', 'generic')) {
        return $env:PORT_ATLAS_PLATFORM
    }
    if ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [System.Runtime.InteropServices.OSPlatform]::Windows
    )) {
        return 'windows'
    }
    if ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [System.Runtime.InteropServices.OSPlatform]::Linux
    )) {
        return 'linux'
    }
    if ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [System.Runtime.InteropServices.OSPlatform]::OSX
    )) {
        return 'macos'
    }
    return 'generic'
}

function Get-ConfigProperty {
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

function Convert-PortEndpoint {
    param([string]$Endpoint)

    if ([string]::IsNullOrWhiteSpace($Endpoint)) {
        return [pscustomobject]@{ Address = ''; Port = 0 }
    }

    if ($Endpoint -match '^(?<address>.*):(?<port>\d+|\*)$') {
        $port = if ($Matches.port -eq '*') { 0 } else { [int]$Matches.port }
        return [pscustomobject]@{
            Address = $Matches.address.Trim('[', ']')
            Port = $port
        }
    }
    return [pscustomobject]@{ Address = $Endpoint; Port = 0 }
}

function Convert-NetstatOutput {
    param([string[]]$Lines)

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($line in $Lines) {
        $parts = @($line.Trim() -split '\s+')
        if ($parts.Count -lt 4) {
            continue
        }

        $protocol = $parts[0].ToUpperInvariant()
        if ($protocol -eq 'TCP' -and $parts.Count -ge 5) {
            $localText = $parts[1]
            $remoteText = $parts[2]
            $state = $parts[3].ToUpperInvariant()
            $processId = $parts[4]
        }
        elseif ($protocol -eq 'UDP' -and $parts.Count -ge 4) {
            $localText = $parts[1]
            $remoteText = $parts[2]
            $state = 'OPEN'
            $processId = $parts[3]
        }
        else {
            continue
        }

        $local = Convert-PortEndpoint -Endpoint $localText
        $remote = Convert-PortEndpoint -Endpoint $remoteText
        if ($local.Port -lt 0 -or $local.Port -gt 65535) {
            continue
        }
        $rows.Add([pscustomobject]@{
            Protocol = $protocol
            LocalAddress = $local.Address
            Port = $local.Port
            RemoteAddress = $remote.Address
            RemotePort = $remote.Port
            State = $state
            ProcessId = [int]$processId
            ProcessNameHint = ''
        })
    }
    return $rows.ToArray()
}

function Convert-SsOutput {
    param([string[]]$Lines)

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($line in $Lines) {
        $parts = @($line.Trim() -split '\s+')
        if ($parts.Count -lt 6) {
            continue
        }

        $protocolRaw = $parts[0].ToLowerInvariant()
        if ($protocolRaw -notin @('tcp', 'udp')) {
            continue
        }
        $localText = $parts[4]
        $remoteText = $parts[5]
        if ($localText -like '*->*') {
            $endpoints = $localText -split '->', 2
            $localText = $endpoints[0]
            $remoteText = $endpoints[1]
        }
        $stateRaw = $parts[1].ToUpperInvariant()
        $state = switch ($stateRaw) {
            'LISTEN' { 'LISTENING' }
            'UNCONN' { 'OPEN' }
            'ESTAB' { 'ESTABLISHED' }
            'TIME-WAIT' { 'TIME_WAIT' }
            'CLOSE-WAIT' { 'CLOSE_WAIT' }
            'SYN-SENT' { 'SYN_SENT' }
            default { $stateRaw }
        }
        if ($protocolRaw -eq 'udp') {
            $state = 'OPEN'
        }

        $processName = ''
        $processId = 0
        $joined = $line
        if ($joined -match 'users:\(\("(?<name>[^"]+)",pid=(?<pid>\d+)') {
            $processName = $Matches.name
            $processId = [int]$Matches.pid
        }

        $local = Convert-PortEndpoint -Endpoint $localText
        $remote = Convert-PortEndpoint -Endpoint $remoteText
        if ($local.Port -lt 0 -or $local.Port -gt 65535) {
            continue
        }
        $rows.Add([pscustomobject]@{
            Protocol = $protocolRaw.ToUpperInvariant()
            LocalAddress = $local.Address
            Port = $local.Port
            RemoteAddress = $remote.Address
            RemotePort = $remote.Port
            State = $state
            ProcessId = $processId
            ProcessNameHint = $processName
        })
    }
    return $rows.ToArray()
}

function Convert-LsofOutput {
    param([string[]]$Lines)

    $rows = New-Object System.Collections.Generic.List[object]
    $currentProcessId = 0
    $currentProcessName = ''
    $current = @{
        Protocol = ''
        Name = ''
        State = ''
    }

    $flush = {
        if ($current.Protocol -and $current.Name) {
            $parts = $current.Name -split '->', 2
            $local = Convert-PortEndpoint -Endpoint $parts[0]
            $remote = Convert-PortEndpoint -Endpoint $(if ($parts.Count -gt 1) { $parts[1] } else { '' })
            $state = if ($current.Protocol -eq 'UDP') {
                'OPEN'
            }
            elseif ($current.State) {
                if ($current.State -eq 'LISTEN') { 'LISTENING' } else { $current.State }
            }
            else {
                'UNKNOWN'
            }
            if ($local.Port -ge 0 -and $local.Port -le 65535) {
                $rows.Add([pscustomobject]@{
                    Protocol = $current.Protocol
                    LocalAddress = $local.Address
                    Port = $local.Port
                    RemoteAddress = $remote.Address
                    RemotePort = $remote.Port
                    State = $state
                    ProcessId = $currentProcessId
                    ProcessNameHint = $currentProcessName
                })
            }
        }
    }

    foreach ($line in $Lines) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }
        $prefix = $line.Substring(0, 1)
        $value = $line.Substring(1)
        switch -CaseSensitive ($prefix) {
            'p' {
                & $flush
                $currentProcessId = [int]$value
                $currentProcessName = ''
                $current = @{ Protocol = ''; Name = ''; State = '' }
            }
            'c' {
                $currentProcessName = $value
            }
            'P' {
                & $flush
                $current = @{ Protocol = $value.ToUpperInvariant(); Name = ''; State = '' }
            }
            'n' {
                if ($current.Name) {
                    & $flush
                }
                $current.Name = $value
                $current.State = ''
            }
            'T' {
                if ($value -like 'ST=*') {
                    $current.State = $value.Substring(3)
                }
            }
        }
    }
    & $flush
    return $rows.ToArray()
}

function Get-PortNote {
    param(
        [int]$PortNumber,
        [object]$KnownServices
    )

    $service = Get-ConfigProperty -Object $KnownServices.services -Name ([string]$PortNumber)
    if ($null -eq $service) {
        return ''
    }
    return [string]$service
}

function Get-ObservationPolicy {
    param(
        [object]$Thresholds,
        [string]$Name = 'balanced'
    )

    $policy = Get-ConfigProperty -Object $Thresholds -Name $Name
    if ($null -eq $policy) {
        throw "Unknown observation threshold policy: $Name"
    }
    return [pscustomobject]@{
        Name = $Name
        Label = [string]$policy.label
        Description = [string]$policy.description
        ShowScore = [int]$policy.showScore
        HighScore = [int]$policy.highScore
        SurgeMinimumRatio = [double]$policy.surgeMinimumRatio
        SurgeMinimumEndpoints = [int]$policy.surgeMinimumEndpoints
    }
}

function Get-NormalizedProcessName {
    param(
        [string]$ProcessName,
        [object]$Normalization
    )

    $name = ([string]$ProcessName).Trim().Trim('"').Trim("'")
    if ([string]::IsNullOrWhiteSpace($name)) {
        return ''
    }
    $name = ($name -split '[\\/]')[-1].Trim().ToLowerInvariant()
    foreach ($extension in @($Normalization.stripExtensions)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$extension) -and $name.EndsWith(
            ([string]$extension).ToLowerInvariant()
        )) {
            $name = $name.Substring(0, $name.Length - ([string]$extension).Length)
        }
    }
    foreach ($suffix in @($Normalization.helperSuffixes)) {
        $normalizedSuffix = ([string]$suffix).ToLowerInvariant()
        if (-not [string]::IsNullOrWhiteSpace($normalizedSuffix) -and $name.EndsWith($normalizedSuffix)) {
            $name = $name.Substring(0, $name.Length - $normalizedSuffix.Length)
        }
    }
    return ([regex]::Replace($name, '\s+', ' ')).Trim()
}

function Get-CleanApplicationMetadata {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }
    $clean = [regex]::Replace($Value, '\s+', ' ').Trim()
    $clean = $clean.Replace('®', '').Replace('™', '')
    $clean = [regex]::Replace($clean, '\s*,\s*version\s+.*$', '', 'IgnoreCase')
    $clean = [regex]::Replace($clean, '\s+version\s+\d+(?:\.\d+)*.*$', '', 'IgnoreCase')
    if ($clean.Length -gt 80) {
        $clean = $clean.Substring(0, 77).TrimEnd() + '...'
    }
    if ($clean -match '^(windows operating system|microsoft windows operating system|application|program)$') {
        return ''
    }
    return $clean
}

function Resolve-ApplicationIdentity {
    param(
        [string]$ProcessName,
        [string]$Description,
        [string]$ProductName,
        [string]$CompanyName,
        [object]$Aliases
    )

    $normalization = Get-ConfigProperty -Object $Aliases -Name 'normalization'
    $normalized = Get-NormalizedProcessName -ProcessName $ProcessName -Normalization $normalization
    if ([string]::IsNullOrWhiteSpace($normalized) -or $normalized -like 'pid *') {
        return [pscustomobject]@{
            Name = '未知应用'
            Source = 'unknown'
            Confidence = 'none'
            NormalizedProcessName = $normalized
        }
    }

    foreach ($aliasGroup in @('common', (Get-PortAtlasPlatform))) {
        if ([string]::IsNullOrWhiteSpace($aliasGroup)) {
            continue
        }
        $group = Get-ConfigProperty -Object $Aliases -Name $aliasGroup
        $alias = Get-ConfigProperty -Object $group -Name $normalized
        if ($alias) {
            return [pscustomobject]@{
                Name = [string]$alias
                Source = 'alias'
                Confidence = 'high'
                NormalizedProcessName = $normalized
            }
        }
    }

    $cleanProduct = Get-CleanApplicationMetadata -Value $ProductName
    $cleanDescription = Get-CleanApplicationMetadata -Value $Description
    $searchValues = @(
        $normalized,
        $cleanProduct.ToLowerInvariant(),
        $cleanDescription.ToLowerInvariant()
    )
    foreach ($family in @($Aliases.softwareFamilies)) {
        foreach ($patternValue in @($family.patterns)) {
            $pattern = ([string]$patternValue).ToLowerInvariant()
            foreach ($searchValue in $searchValues) {
                if (-not [string]::IsNullOrWhiteSpace($searchValue) -and $searchValue.Contains($pattern)) {
                    return [pscustomobject]@{
                        Name = [string]$family.name
                        Source = 'software-family'
                        Confidence = 'high'
                        NormalizedProcessName = $normalized
                    }
                }
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($cleanProduct)) {
        return [pscustomobject]@{
            Name = $cleanProduct
            Source = 'product'
            Confidence = 'medium'
            NormalizedProcessName = $normalized
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($cleanDescription)) {
        return [pscustomobject]@{
            Name = $cleanDescription
            Source = 'description'
            Confidence = 'medium'
            NormalizedProcessName = $normalized
        }
    }

    $technicalName = (($ProcessName -split '[\\/]')[-1]).Trim().Trim('"').Trim("'")
    foreach ($extension in @($normalization.stripExtensions)) {
        if ($technicalName.EndsWith(([string]$extension), [StringComparison]::OrdinalIgnoreCase)) {
            $technicalName = $technicalName.Substring(0, $technicalName.Length - ([string]$extension).Length)
        }
    }
    $displayName = if (-not [string]::IsNullOrWhiteSpace($CompanyName) -and $normalized.Length -le 4) {
        "$technicalName ($(Get-CleanApplicationMetadata -Value $CompanyName))"
    }
    else {
        $technicalName
    }
    return [pscustomobject]@{
        Name = $displayName
        Source = 'process'
        Confidence = 'low'
        NormalizedProcessName = $normalized
    }
}

function Get-FriendlyApplicationName {
    param(
        [string]$ProcessName,
        [string]$Description,
        [string]$ProductName,
        [string]$CompanyName = '',
        [object]$Aliases
    )

    $identity = Resolve-ApplicationIdentity `
        -ProcessName $ProcessName `
        -Description $Description `
        -ProductName $ProductName `
        -CompanyName $CompanyName `
        -Aliases $Aliases
    return $identity.Name
}

function Test-ProcessClass {
    param(
        [string]$ProcessName,
        [string]$ApplicationName,
        [object]$ProcessClasses,
        [string[]]$ClassNames = @()
    )

    $search = "$ProcessName $ApplicationName".ToLowerInvariant()
    $matchedClasses = New-Object System.Collections.Generic.List[string]
    foreach ($className in @($ProcessClasses.PSObject.Properties.Name)) {
        if ($ClassNames.Count -gt 0 -and $className -notin $ClassNames) {
            continue
        }
        foreach ($patternValue in @((Get-ConfigProperty -Object $ProcessClasses -Name $className))) {
            $pattern = ([string]$patternValue).ToLowerInvariant()
            if (
                -not [string]::IsNullOrWhiteSpace($pattern) -and
                $search -match (
                    '(?i)(^|[^a-z0-9])' +
                    [regex]::Escape($pattern) +
                    '(\d+|[^a-z0-9]|$)'
                )
            ) {
                $matchedClasses.Add($className)
                break
            }
        }
    }
    return @($matchedClasses.ToArray())
}

function Test-PortAtlasListener {
    param([object]$Connection)

    if ($null -eq $Connection) {
        return $false
    }
    if ($Connection.Protocol -eq 'TCP') {
        return ($Connection.State -eq 'LISTENING')
    }
    if ($Connection.Protocol -ne 'UDP') {
        return $false
    }

    return (
        [int]$Connection.RemotePort -le 0 -or
        [string]::IsNullOrWhiteSpace([string]$Connection.RemoteAddress) -or
        $Connection.RemoteAddress -in @('0.0.0.0', '::', '*', '[::]')
    )
}

function Test-SystemProcessName {
    param(
        [string]$ProcessName,
        [object[]]$SystemProcesses
    )

    if ([string]::IsNullOrWhiteSpace($ProcessName)) {
        return $false
    }
    $normalized = $ProcessName.ToLowerInvariant()
    return @($SystemProcesses | ForEach-Object { ([string]$_).ToLowerInvariant() }) -contains $normalized
}

function Test-TrustedSystemPath {
    param(
        [string]$ExecutablePath,
        [string]$PlatformName,
        [object]$TrustedSystemPaths
    )

    if ([string]::IsNullOrWhiteSpace($ExecutablePath)) {
        return $true
    }
    $prefixes = @(Get-ConfigProperty -Object $TrustedSystemPaths -Name $PlatformName)
    if ($prefixes.Count -eq 0) {
        return $false
    }
    $normalizedPath = $ExecutablePath.Replace('\', '/')
    $comparison = if ($PlatformName -eq 'windows') {
        [StringComparison]::OrdinalIgnoreCase
    }
    else {
        [StringComparison]::Ordinal
    }
    foreach ($prefixValue in $prefixes) {
        $prefix = [string]$prefixValue
        if ($PlatformName -eq 'windows') {
            $systemRoot = [Environment]::GetEnvironmentVariable('SystemRoot')
            $programFiles = [Environment]::GetEnvironmentVariable('ProgramFiles')
            if ([string]::IsNullOrWhiteSpace($systemRoot)) {
                $systemRoot = 'C:\Windows'
            }
            if ([string]::IsNullOrWhiteSpace($programFiles)) {
                $programFiles = 'C:\Program Files'
            }
            $prefix = $prefix.Replace('%SystemRoot%', $systemRoot).Replace('%ProgramFiles%', $programFiles)
        }
        else {
            $prefix = [Environment]::ExpandEnvironmentVariables($prefix)
        }
        $prefix = $prefix.Replace('\', '/')
        if (
            -not [string]::IsNullOrWhiteSpace($prefix) -and
            $normalizedPath.StartsWith($prefix, $comparison)
        ) {
            return $true
        }
    }
    return $false
}

function New-SuppressedListenerAssessment {
    param(
        [object]$ProcessInfo,
        [string]$RuleCode,
        [string]$Rule,
        [string[]]$RiskCodes = @(),
        [string[]]$RiskFactors = @(),
        [int]$Score = 0
    )

    return [pscustomobject]@{
        ShouldShow = $false
        Candidate = $false
        Severity = 'normal'
        Score = $Score
        ProcessInfo = $ProcessInfo
        RiskFactors = @($RiskFactors)
        RiskCodes = @($RiskCodes)
        Rule = $Rule
        RuleCode = $RuleCode
    }
}

function Get-SurgeAssessment {
    param(
        [int]$EndpointCount,
        [double]$Median,
        [int]$SampleCount,
        [int]$HistoryCount,
        [object]$Defaults,
        [object]$ObservationPolicy
    )

    if (
        $SampleCount -lt [int]$Defaults.surgeMinimumSamples -or
        $HistoryCount -lt [int]$Defaults.surgeHistorySamples -or
        $Median -lt [double]$Defaults.surgeMinimumMedian
    ) {
        return [pscustomobject]@{
            Candidate = $false
            Score = 0
            Ratio = 0
        }
    }

    $ratio = if ($Median -gt 0) { $EndpointCount / $Median } else { 0 }
    $candidate = (
        $ratio -ge [double]$ObservationPolicy.SurgeMinimumRatio -and
        $EndpointCount -ge [int]$ObservationPolicy.SurgeMinimumEndpoints
    )
    $ratioComponent = [Math]::Max(0, ($ratio - 1) * 17)
    $volumeComponent = [Math]::Max(
        0,
        [Math]::Log10([Math]::Max(1, $EndpointCount / 40)) * 22
    )
    $score = [Math]::Min(100, [Math]::Round(18 + $ratioComponent + $volumeComponent))
    return [pscustomobject]@{
        Candidate = $candidate
        Score = if ($candidate) { [int]$score } else { 0 }
        Ratio = [Math]::Round($ratio, 2)
    }
}

function Get-ListenerAssessment {
    param(
        [object]$Listener,
        [object]$ProcessInfo,
        [object]$RuleProfile,
        [object]$Defaults,
        [object]$KnownServices,
        [object]$SignalRules,
        [object]$ObservationPolicy,
        [object]$HistoryContext
    )

    $processName = [string]$ProcessInfo.ProcessName
    $normalizedProcessValue = [string](Get-ConfigProperty `
        -Object $ProcessInfo `
        -Name 'NormalizedProcessName')
    $normalizedProcess = if (-not [string]::IsNullOrWhiteSpace($normalizedProcessValue)) {
        $normalizedProcessValue
    }
    else {
        ([string]$ProcessInfo.ProcessName).ToLowerInvariant()
    }
    $applicationName = [string]$ProcessInfo.Application
    $identityConfidence = [string](Get-ConfigProperty `
        -Object $ProcessInfo `
        -Name 'IdentityConfidence')
    if ([string]::IsNullOrWhiteSpace($identityConfidence)) {
        $identityConfidence = if ($applicationName -eq '未知应用') { 'none' } else { 'medium' }
    }
    $isLoopback = (
        $Listener.LocalAddress -eq '::1' -or
        $Listener.LocalAddress -match '^127\.'
    )
    $isWildcard = $Listener.LocalAddress -in @('0.0.0.0', '::', '[::]', '*')
    $isBrowser = $normalizedProcess -in @(
        $RuleProfile.browserProcesses | ForEach-Object { ([string]$_).ToLowerInvariant() }
    )
    $isSystemName = Test-SystemProcessName `
        -ProcessName $processName `
        -SystemProcesses $RuleProfile.systemProcesses
    $executablePath = [string](Get-ConfigProperty -Object $ProcessInfo -Name 'ExecutablePath')
    $isSystem = $isSystemName -and (Test-TrustedSystemPath `
        -ExecutablePath $executablePath `
        -PlatformName (Get-PortAtlasPlatform) `
        -TrustedSystemPaths $SignalRules.trustedSystemPaths)
    $systemImpersonation = $isSystemName -and -not $isSystem
    $serviceNote = Get-PortNote -PortNumber $Listener.Port -KnownServices $KnownServices
    $isUnrecognized = (
        $applicationName -eq '未知应用' -or
        $identityConfidence -in @('none', 'low') -or
        $processName -like 'PID *' -or
        [string]::IsNullOrWhiteSpace($processName)
    )
    $isRecognized = -not $isUnrecognized
    if ($null -eq $ObservationPolicy) {
        $ObservationPolicy = Get-ObservationPolicy `
            -Thresholds $SignalRules.thresholds `
            -Name 'balanced'
    }
    $scoring = $SignalRules.scoring
    $processClasses = @(
        Test-ProcessClass `
            -ProcessName $normalizedProcess `
            -ApplicationName $applicationName `
            -ProcessClasses $SignalRules.processClasses
    )
    $sensitiveProcessClass = @(
        $processClasses | Where-Object { $_ -in @('database', 'remoteAdmin') }
    ).Count -gt 0
    $servicePatterns = @(@(
        Get-ConfigProperty -Object $SignalRules.serviceProcesses -Name ([string]$Listener.Port)
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $serviceProcessMatches = $false
    if ($servicePatterns.Count -gt 0) {
        $serviceSearch = "$normalizedProcess $($applicationName.ToLowerInvariant())"
        foreach ($patternValue in $servicePatterns) {
            $pattern = ([string]$patternValue).ToLowerInvariant()
            if (
                -not [string]::IsNullOrWhiteSpace($pattern) -and
                $serviceSearch -match (
                    '(?i)(^|[^a-z0-9])' +
                    [regex]::Escape($pattern) +
                    '(\d+|[^a-z0-9]|$)'
                )
            ) {
                $serviceProcessMatches = $true
                break
            }
        }
    }
    $serviceMismatch = $serviceNote -and $servicePatterns.Count -gt 0 -and -not $serviceProcessMatches
    $privilegedMax = [int]$Defaults.PrivilegedPortMax
    $dynamicStart = [int]$Defaults.DynamicPortStart

    $browserNoisePorts = @(Get-ConfigProperty -Object $SignalRules -Name 'browserUdpNoisePorts')
    if (
        $isBrowser -and
        $Listener.Protocol -eq 'UDP' -and
        (
            $Listener.Port -ge $dynamicStart -or
            $browserNoisePorts -contains $Listener.Port
        )
    ) {
        return New-SuppressedListenerAssessment `
            -ProcessInfo $ProcessInfo `
            -RuleCode 'browser_dynamic_udp' `
            -Rule '浏览器临时或发现类 UDP 监听通常用于媒体协商、mDNS 和局域网发现，不进入观察信号。' `
            -RiskCodes @('browser_dynamic_udp') `
            -RiskFactors @('浏览器动态 UDP 端口')
    }
    if ($isSystem -and $Listener.Protocol -eq 'UDP' -and $Listener.Port -ge $dynamicStart) {
        return New-SuppressedListenerAssessment `
            -ProcessInfo $ProcessInfo `
            -RuleCode 'system_dynamic_udp' `
            -Rule '系统组件的临时 UDP 监听已自动降噪。' `
            -RiskCodes @('system_dynamic_udp') `
            -RiskFactors @('系统动态 UDP 端口')
    }
    if (
        $processClasses -contains 'container' -and
        $Listener.Protocol -eq 'UDP' -and
        $Listener.Port -ge $dynamicStart
    ) {
        return New-SuppressedListenerAssessment `
            -ProcessInfo $ProcessInfo `
            -RuleCode 'container_dynamic_udp' `
            -Rule '容器运行时的高频临时 UDP 监听通常属于内部网络转发噪声。' `
            -RiskCodes @('container_dynamic_udp') `
            -RiskFactors @('容器运行时动态 UDP 端口')
    }
    if ($isLoopback -and $isRecognized) {
        return New-SuppressedListenerAssessment `
            -ProcessInfo $ProcessInfo `
            -RuleCode 'loopback_known_application' `
            -Rule '已识别应用的仅本机监听不构成外部暴露，不进入观察信号。' `
            -RiskCodes @('loopback_bind') `
            -RiskFactors @('仅本机回环监听')
    }
    if ($isSystem -and $serviceProcessMatches -and -not $sensitiveProcessClass) {
        return New-SuppressedListenerAssessment `
            -ProcessInfo $ProcessInfo `
            -RuleCode 'system_service_match' `
            -Rule '系统进程使用与其职责匹配的常见服务端口，按正常系统服务降噪。' `
            -RiskCodes @('system_service_match') `
            -RiskFactors @("系统服务端口：$serviceNote")
    }

    $riskFactors = New-Object System.Collections.Generic.List[string]
    $riskCodes = New-Object System.Collections.Generic.List[string]
    $score = 0
    if ($isUnrecognized) {
        $riskFactors.Add('无法可靠确认应用身份')
        $riskCodes.Add('unrecognized_application')
        $score += [int]$scoring.unknownApplication
        if ($isLoopback) {
            $riskFactors.Add('未知应用仅监听本机回环')
            $riskCodes.Add('loopback_unknown')
            $score += [int]$scoring.loopbackUnknown
        }
        else {
            $riskFactors.Add('未知应用绑定到外部可访问地址')
            $riskCodes.Add('unrecognized_external')
            $score += [int]$scoring.unrecognizedExternal
        }
    }
    elseif (-not $isLoopback) {
        $riskFactors.Add('已识别应用新增外部监听')
        $riskCodes.Add('known_external')
        $score += [int]$scoring.knownExternal
        if ($identityConfidence -eq 'medium') {
            $riskFactors.Add('应用名称仅由产品或文件描述推断')
            $riskCodes.Add('medium_identity_confidence')
            $score += [int]$scoring.mediumIdentityRisk
        }
    }

    if ($isWildcard -and -not $isLoopback) {
        $riskFactors.Add('绑定所有网络接口')
        $riskCodes.Add('wildcard_bind')
        $score += [int]$scoring.wildcardBind
    }
    elseif (-not $isLoopback) {
        $riskFactors.Add('绑定非回环地址')
        $riskCodes.Add('non_loopback_bind')
        $score += [int]$scoring.specificExternalBind
    }
    if (-not $isLoopback) {
        if ($Listener.Protocol -eq 'TCP') {
            $score += [int]$scoring.tcpExternal
        }
        elseif ($Listener.Protocol -eq 'UDP') {
            $score += [int]$scoring.udpExternal
        }
    }
    if ($isSystem) {
        $score += [int]$scoring.systemRecognized
    }
    elseif ($isRecognized) {
        $riskFactors.Add('非系统进程')
        $riskCodes.Add('non_system_process')
        $score += [int]$scoring.nonSystemProcess
    }
    if ($systemImpersonation) {
        $riskFactors.Add('进程名类似系统服务，但可执行文件不在受信任系统目录')
        $riskCodes.Add('system_process_impersonation')
        $score += [int]$scoring.systemImpersonation
    }
    $expectedServerPort = $serviceProcessMatches -and ($processClasses -contains 'server')
    if ($Listener.Port -le $privilegedMax -and -not $isSystem -and -not $expectedServerPort) {
        $riskFactors.Add("使用特权端口 0–$privilegedMax")
        $riskCodes.Add('privileged_port')
        $score += [int]$scoring.privilegedPort
        $score += [int]$scoring.privilegedNonSystem
    }
    if ($Listener.Port -ge $dynamicStart -and -not $isLoopback) {
        $riskFactors.Add('使用动态/临时端口')
        $riskCodes.Add('dynamic_port')
        $score += [int]$scoring.dynamicPort
    }
    elseif ($Listener.Port -ge 32768) {
        $riskFactors.Add('使用常见高位端口')
        $riskCodes.Add('high_port')
        $score += [int]$scoring.highPort
    }
    if ($serviceMismatch) {
        $riskFactors.Add("端口通常用于 $serviceNote，但进程与该服务不匹配")
        $riskCodes.Add('service_port_mismatch')
        $score += [int]$scoring.servicePortMismatch
    }
    elseif ($serviceProcessMatches) {
        $riskFactors.Add("进程与常见服务端口 $serviceNote 匹配")
        $riskCodes.Add('service_port_match')
        $score += [int]$scoring.servicePortMatch
    }

    foreach ($portClass in @('developer', 'remoteAdmin', 'proxy', 'suspicious')) {
        if (@(Get-ConfigProperty -Object $SignalRules.portClasses -Name $portClass) -contains $Listener.Port) {
            switch ($portClass) {
                'developer' {
                    $riskFactors.Add('使用开发或调试常用端口')
                    $riskCodes.Add('developer_port')
                    $score += [int]$scoring.developerPort
                }
                'remoteAdmin' {
                    $riskFactors.Add('使用远程管理常用端口')
                    $riskCodes.Add('remote_admin_port')
                    $score += [int]$scoring.remoteAdminPort
                }
                'proxy' {
                    $riskFactors.Add('使用代理或隧道常用端口')
                    $riskCodes.Add('proxy_port')
                    $score += [int]$scoring.proxyPort
                }
                'suspicious' {
                    $riskFactors.Add('使用常见的非标准或滥用端口')
                    $riskCodes.Add('suspicious_port')
                    $score += [int]$scoring.suspiciousPort
                }
            }
        }
    }
    if ($sensitiveProcessClass -and -not $isLoopback) {
        $riskFactors.Add('数据库、远程管理或代理隧道进程提供外部访问')
        $riskCodes.Add('sensitive_external_service')
        $score += [int]$scoring.sensitiveService
    }
    if ($processClasses -contains 'developer' -and -not $isLoopback) {
        $riskCodes.Add('developer_process')
    }
    if ($processClasses -contains 'peerToPeer' -and -not $isLoopback) {
        $riskFactors.Add('对等网络进程')
        $riskCodes.Add('peer_to_peer_process')
        $score += [int]$scoring.peerToPeerProcess
    }
    $historyEnabled = [bool](Get-ConfigProperty -Object $HistoryContext -Name 'Enabled')
    if ($historyEnabled) {
        if ([bool](Get-ConfigProperty -Object $HistoryContext -Name 'IsNewApplication')) {
            $riskFactors.Add('应用首次出现在端口历史中')
            $riskCodes.Add('history_new_application')
            $score += [int]$scoring.historyNewApplication
            if ($isUnrecognized) {
                $riskFactors.Add('历史记录中首次出现且无法确认应用身份')
                $riskCodes.Add('history_new_unknown_application')
                $score += [int]$scoring.historyUnknownApplication
            }
        }
        if ([bool](Get-ConfigProperty -Object $HistoryContext -Name 'IsUncommonApplicationPort')) {
            $riskFactors.Add('应用使用了其历史记录中未出现的端口')
            $riskCodes.Add('history_uncommon_application_port')
            $score += [int]$scoring.historyUncommonApplicationPort
        }
        if ([bool](Get-ConfigProperty -Object $HistoryContext -Name 'IsNewGlobalPort')) {
            $riskFactors.Add('该协议端口首次进入全局端口历史')
            $riskCodes.Add('history_new_global_port')
            $score += [int]$scoring.historyNewGlobalPort
        }
        $recentListenerPortCount = [int](Get-ConfigProperty `
            -Object $HistoryContext `
            -Name 'RecentListenerPortCount' `
            -Fallback 0)
        $rapidPortThreshold = [int](Get-ConfigProperty `
            -Object $SignalRules.history `
            -Name 'rapidListenerPortThreshold' `
            -Fallback 4)
        if ($recentListenerPortCount -ge $rapidPortThreshold) {
            $riskFactors.Add('应用近期快速轮换多个新监听端口')
            $riskCodes.Add('history_rapid_port_churn')
            $score += [int]$scoring.historyRapidPortChurn
        }
    }

    $score = [Math]::Max(0, [Math]::Min(100, $score))
    $candidate = $score -ge [int]$ObservationPolicy.ShowScore
    $severity = if ($score -ge [int]$ObservationPolicy.HighScore) { 'high' } else { 'notice' }
    $ruleCode = if ($isUnrecognized) {
        'unrecognized_external'
    }
    elseif ($systemImpersonation) {
        'system_process_impersonation'
    }
    elseif ([bool](Get-ConfigProperty -Object $HistoryContext -Name 'IsUncommonApplicationPort')) {
        'uncommon_application_port'
    }
    elseif ($serviceMismatch) {
        'service_port_mismatch'
    }
    elseif ($sensitiveProcessClass) {
        'sensitive_external_service'
    }
    elseif ($Listener.Port -le $privilegedMax -and -not $isSystem) {
        'non_system_privileged'
    }
    elseif ($isLoopback) {
        'unknown_loopback'
    }
    else {
        'known_application_external'
    }
    $rule = switch ($ruleCode) {
        'unrecognized_external' { '应用身份不足，同时存在外部绑定，需要优先核查进程和来源。' }
        'service_port_mismatch' { '进程身份与常见服务端口不匹配，可能属于误配置、端口冲突或异常复用。' }
        'sensitive_external_service' { '数据库、远程管理或代理隧道类服务可扩大攻击面，建议确认访问控制。' }
        'non_system_privileged' { '非系统进程使用特权端口，需要核对权限来源和绑定地址。' }
        'system_process_impersonation' { '进程名与系统服务相似，但可执行文件路径不可信，需要优先核对来源。' }
        'uncommon_application_port' { '应用开始使用此前未记录过的端口，需要结合应用更新、配置变化和来源进行核对。' }
        'unknown_loopback' { '未知应用仅在本机监听；高覆盖模式会保留为低风险候选。' }
        default { '已识别应用新增外部监听，按绑定范围和端口语义计算观察分数。' }
    }
    if ($isUnrecognized -and $Listener.Port -le $privilegedMax -and -not $isSystem) {
        $ruleCode = 'unrecognized_external'
        $rule = '未知应用占用特权端口，结合身份缺失和权限范围优先核查。'
    }

    return [pscustomobject]@{
        ShouldShow = $candidate
        Candidate = $candidate
        Severity = $severity
        Score = $score
        ProcessInfo = $ProcessInfo
        RiskFactors = @($riskFactors.ToArray())
        RiskCodes = @($riskCodes.ToArray())
        Rule = $rule
        RuleCode = $ruleCode
    }
}

function Test-PortProfile {
    param([object[]]$Ranges)

    $errors = New-Object System.Collections.Generic.List[string]
    $sorted = @($Ranges | Sort-Object { [int]$_.start })
    if ($sorted.Count -ne 12) {
        $errors.Add("Expected 12 ranges, found $($sorted.Count).")
    }
    if ($sorted.Count -gt 0) {
        if ([int]$sorted[0].start -ne 0) {
            $errors.Add('The first range must start at 0.')
        }
        if ([int]$sorted[$sorted.Count - 1].end -ne 65535) {
            $errors.Add('The last range must end at 65535.')
        }
    }
    for ($index = 1; $index -lt $sorted.Count; $index++) {
        if ([int]$sorted[$index].start -ne ([int]$sorted[$index - 1].end + 1)) {
            $errors.Add("Gap or overlap between ranges $index and $($index + 1).")
        }
    }
    return [pscustomobject]@{
        IsValid = $errors.Count -eq 0
        Errors = @($errors.ToArray())
    }
}

Export-ModuleMember -Function @(
    'Get-PortAtlasPlatform',
    'Get-ConfigProperty',
    'Convert-PortEndpoint',
    'Convert-NetstatOutput',
    'Convert-SsOutput',
    'Convert-LsofOutput',
    'Get-PortNote',
    'Get-ObservationPolicy',
    'Resolve-ApplicationIdentity',
    'Get-FriendlyApplicationName',
    'Test-ProcessClass',
    'Get-SurgeAssessment',
    'Test-PortAtlasListener',
    'Test-SystemProcessName',
    'Test-TrustedSystemPath',
    'Get-ListenerAssessment',
    'Test-PortProfile'
)
