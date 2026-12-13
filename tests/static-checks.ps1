$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

$powershellFiles = @(
    @('src', 'server.ps1'),
    @('src', 'PortAtlas.Rules.psm1'),
    @('src', 'PortAtlas.History.psm1'),
    @('scripts', 'control.ps1'),
    @('scripts', 'PortAtlas.Control.psm1'),
    @('tests', 'run-tests.ps1'),
    @('tests', 'static-checks.ps1'),
    @('tests', 'capture-ui.ps1')
)

foreach ($pathParts in $powershellFiles) {
    $path = Join-Path $projectRoot $pathParts[0]
    $path = Join-Path $path $pathParts[1]
    $relativePath = "$($pathParts[0])/$($pathParts[1])"
    $tokens = $null
    $errors = $null
    [Management.Automation.Language.Parser]::ParseFile(
        $path,
        [ref]$tokens,
        [ref]$errors
    ) | Out-Null
    if ($errors.Count -gt 0) {
        throw "PowerShell parse errors in ${relativePath}: $($errors.Message -join '; ')"
    }
}

$node = Get-Command node -ErrorAction Stop
& $node.Source --check (Join-Path $projectRoot 'src\app.js')
if ($LASTEXITCODE -ne 0) {
    throw 'src/app.js failed the JavaScript syntax check.'
}

foreach ($jsonFile in @(
    'app-aliases.json',
    'known-services.json',
    'port-profiles.json',
    'signal-rules.json'
)) {
    $configPath = Join-Path (Join-Path $projectRoot 'config') $jsonFile
    $jsonText = Get-Content $configPath -Raw -Encoding UTF8
    $jsonText | ConvertFrom-Json | Out-Null

    $document = [Text.Json.JsonDocument]::Parse($jsonText)
    $duplicatePaths = New-Object System.Collections.Generic.List[string]
    function Find-DuplicateJsonProperty {
        param(
            [Text.Json.JsonElement]$Element,
            [string]$Path
        )

        if ($Element.ValueKind -eq [Text.Json.JsonValueKind]::Object) {
            $seen = [Collections.Generic.HashSet[string]]::new(
                [StringComparer]::Ordinal
            )
            foreach ($property in $Element.EnumerateObject()) {
                if (-not $seen.Add($property.Name)) {
                    $duplicatePaths.Add("$Path.$($property.Name)")
                }
                Find-DuplicateJsonProperty `
                    -Element $property.Value `
                    -Path "$Path.$($property.Name)"
            }
        }
        elseif ($Element.ValueKind -eq [Text.Json.JsonValueKind]::Array) {
            $index = 0
            foreach ($item in $Element.EnumerateArray()) {
                Find-DuplicateJsonProperty -Element $item -Path "$Path[$index]"
                $index++
            }
        }
    }
    Find-DuplicateJsonProperty -Element $document.RootElement -Path $jsonFile
    $document.Dispose()
    if ($duplicatePaths.Count -gt 0) {
        throw "Duplicate JSON properties: $($duplicatePaths -join ', ')"
    }
}

Write-Host 'PASS: static validation.'
