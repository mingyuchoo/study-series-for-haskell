$ErrorActionPreference = 'Stop'
$programArguments = $args

function Invoke-Tool {
    param([string]$Command)
    & $Command @args
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

Push-Location -LiteralPath (Join-Path $PSScriptRoot '..')
try {
    # Select project sources without descending into build directories.
    [string[]]$sources = @(
        Get-ChildItem -LiteralPath . -Filter '*.hs' -File
        foreach ($directory in 'app', 'src', 'test') {
            if (Test-Path -LiteralPath $directory -PathType Container) {
                Get-ChildItem -LiteralPath $directory -Filter '*.hs' -File -Recurse
            }
        }
    ) | ForEach-Object { $_.FullName }

    Write-Host '==> Format'
    Invoke-Tool fourmolu --mode inplace @sources

    Write-Host '==> Lint'
    Invoke-Tool hlint --no-exit-code @sources

    Write-Host '==> Build'
    Invoke-Tool stack build

    Write-Host '==> Test'
    Invoke-Tool stack test

    Write-Host '==> Run'
    Invoke-Tool stack run '--' @programArguments
} finally {
    Pop-Location
}
