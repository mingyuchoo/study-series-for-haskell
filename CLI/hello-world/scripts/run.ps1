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

    $buildDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $buildDirectory | Out-Null
    try {
        $program = Join-Path $buildDirectory 'hello-world'
        if ($env:OS -eq 'Windows_NT') {
            $program += '.exe'
        }

        Write-Host '==> Build'
        Invoke-Tool ghc --make HelloWorld.hs -outputdir $buildDirectory -o $program

        Write-Host '==> Test'
        $output = Invoke-Tool $program
        if (($output -join "`n") -cne 'Hello, Haskell!') {
            throw "Unexpected program output: $output"
        }

        Write-Host '==> Run'
        Invoke-Tool $program @programArguments
    } finally {
        Remove-Item -LiteralPath $buildDirectory -Recurse -Force
    }
} finally {
    Pop-Location
}
