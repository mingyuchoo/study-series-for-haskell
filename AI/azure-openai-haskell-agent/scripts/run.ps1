[CmdletBinding()]
param(
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

foreach ($tool in @('stack', 'fourmolu', 'stylish-haskell', 'hlint', 'node', 'pnpm')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $tool"
    }
}

$root = Split-Path -Parent $PSScriptRoot
Push-Location (Join-Path $root 'frontend')
try {
    Write-Host "`n==> Frontend: install, format, lint, build and test"
    Invoke-Checked pnpm @('install', '--frozen-lockfile')
    Invoke-Checked pnpm @('dlx', 'prettier@3.6.2', '--single-quote', '--no-semi', '--write', 'src', 'index.html', 'vite.config.ts', 'eslint.config.js')
    Invoke-Checked pnpm @('run', 'lint')
    Invoke-Checked pnpm @('run', 'build')
    $package = Get-Content -Raw -LiteralPath 'package.json' | ConvertFrom-Json
    if ($package.scripts.test) {
        Invoke-Checked pnpm @('run', 'test')
    } else {
        Write-Host 'No frontend test script. Checking the generated HTML and JavaScript bundle.'
        $index = Get-Item -LiteralPath 'dist/index.html' -ErrorAction SilentlyContinue
        $bundles = @(Get-ChildItem -LiteralPath 'dist/assets' -Filter '*.js' -File -ErrorAction SilentlyContinue)
        if (-not $index -or $index.Length -eq 0 -or $bundles.Count -eq 0) {
            throw 'Expected a generated index.html and JavaScript bundle.'
        }
        foreach ($bundle in $bundles) {
            Invoke-Checked node @('--check', $bundle.FullName)
        }
    }

    Write-Host "`n==> Backend: format, lint, build and test"
    Set-Location (Join-Path $root 'backend')
    $sourceDirs = @('app', 'src')
    if (Test-Path -LiteralPath 'test' -PathType Container) {
        $sourceDirs += 'test'
    }
    foreach ($file in (Get-ChildItem -LiteralPath $sourceDirs -Recurse -Filter '*.hs' -File)) {
        Invoke-Checked fourmolu @('--mode', 'inplace', '--config', 'fourmolu.yaml', $file.FullName)
        Invoke-Checked stylish-haskell @('--config', '.stylish-haskell.yaml', '-i', $file.FullName)
    }
    # Report existing HLint suggestions without blocking the build.
    Invoke-Checked hlint (@('--no-exit-code') + $sourceDirs)
    $static = Join-Path $root 'backend/static'
    New-Item -ItemType Directory -Path $static -Force | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $root 'frontend/dist') -Force |
        Copy-Item -Destination $static -Recurse -Force
    Invoke-Checked stack @('build')
    Invoke-Checked stack @('test')

    if (-not $Check) {
        Write-Host "`n==> Starting the app at http://localhost:8000"
        Invoke-Checked stack @('exec', 'backend-exe')
    }
} finally {
    Pop-Location
}
