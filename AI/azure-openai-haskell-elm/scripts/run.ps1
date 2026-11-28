[CmdletBinding()]
param(
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)

    $application = Get-Command $Command -CommandType Application | Select-Object -First 1
    & $application.Source @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

$root = Split-Path -Parent $PSScriptRoot
$frontend = Join-Path $root 'frontend'
$hasElmTests = Test-Path -LiteralPath (Join-Path $frontend 'tests') -PathType Container
$tools = @('elm', 'elm-format', 'elm-review', 'node', 'fourmolu', 'stylish-haskell', 'hlint', 'stack')
if ($hasElmTests) {
    $tools += 'elm-test'
}
foreach ($tool in $tools) {
    if (-not (Get-Command $tool -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $tool"
    }
}

Push-Location $frontend
try {
    Write-Host "`n==> Frontend: format, lint, build and test"
    $elmSources = @('src', 'review/src')
    if ($hasElmTests) {
        $elmSources += 'tests'
    }
    Invoke-Checked elm-format ($elmSources + '--yes')
    Invoke-Checked elm-review @('--config', 'review')
    Invoke-Checked elm @('make', 'src/Main.elm', '--output=public/elm.js', '--optimize')
    if ($hasElmTests) {
        Invoke-Checked elm-test
    } else {
        Write-Host 'No Elm test suite. Checking the generated JavaScript bundle.'
        if ((Get-Item -LiteralPath 'public/elm.js').Length -eq 0) {
            throw 'Expected a nonempty public/elm.js.'
        }
        Invoke-Checked node @('--check', 'public/elm.js')
    }

    Write-Host "`n==> Backend: format, lint, build and test"
    Set-Location (Join-Path $root 'backend')
    $haskellSources = @('app', 'src')
    if (Test-Path -LiteralPath 'test' -PathType Container) {
        $haskellSources += 'test'
    }
    foreach ($file in (Get-ChildItem -LiteralPath $haskellSources -Recurse -Filter '*.hs' -File)) {
        Invoke-Checked fourmolu @('--mode', 'inplace', '--config', 'fourmolu.yaml', $file.FullName)
    }
    Invoke-Checked stylish-haskell (@('--config', '.stylish-haskell.yaml', '--recursive', '--inplace') + $haskellSources)
    # Report existing HLint hints and continue to the build.
    Invoke-Checked hlint (@('--no-exit-code') + $haskellSources)

    New-Item -ItemType Directory -Path 'static' -Force | Out-Null
    Copy-Item -LiteralPath @('../frontend/public/index.html', '../frontend/public/elm.js') -Destination 'static' -Force
    Invoke-Checked stack @('build')
    Invoke-Checked stack @('test')

    if (-not $Check) {
        Write-Host "`n==> Starting the backend with the Elm frontend"
        Invoke-Checked stack @('exec', 'backend-exe')
    }
} finally {
    Pop-Location
}
