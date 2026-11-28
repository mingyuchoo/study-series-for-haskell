$ErrorActionPreference = 'Stop'
$programArguments = $args

# The infrastructure package uses POSIX APIs and the acceptance suite uses Bash.
if ($env:OS -eq 'Windows_NT') {
    $runner = Join-Path $PSScriptRoot 'run.sh'
    $wslRunner = & wsl.exe --exec wslpath -u $runner
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    & wsl.exe --exec bash $wslRunner @programArguments
    exit $LASTEXITCODE
}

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
        foreach ($directory in 'apps', 'packages') {
            if (Test-Path -LiteralPath $directory -PathType Container) {
                Get-ChildItem -LiteralPath $directory -Filter '*.hs' -File -Recurse
            }
        }
    ) | ForEach-Object { $_.FullName }

    Write-Host '==> Format'
    Invoke-Tool fourmolu --mode inplace @sources
    Invoke-Tool stylish-haskell --inplace @sources

    Write-Host '==> Lint'
    Invoke-Tool hlint --no-exit-code @sources

    Write-Host '==> Build'
    Invoke-Tool cabal build all

    Write-Host '==> Test'
    Invoke-Tool cabal test all

    Write-Host '==> Run'
    if ($programArguments.Count -eq 0) {
        $programArguments = @('--help')
    }
    Invoke-Tool cabal run -v0 git-puller '--' @programArguments
} finally {
    Pop-Location
}
