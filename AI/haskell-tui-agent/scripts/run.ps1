#Requires -Version 5.1
<#
.SYNOPSIS
Installs dependencies, formats, lints, verifies with LiquidHaskell, builds and
tests haskell-agent, then opens its terminal UI.

.DESCRIPTION
The Windows counterpart of scripts/run.sh. The terminal UI is opened only when
the script runs from an interactive terminal.

.PARAMETER SkipInstall
Do not update the package index, install fourmolu or hlint, or build dependencies.

.PARAMETER SkipLiquid
Do not verify with LiquidHaskell (which needs z3 on PATH).

.PARAMETER SkipRun
Stop after the tests.

.EXAMPLE
scripts\run.ps1

.EXAMPLE
scripts\run.ps1 -SkipInstall

.EXAMPLE
scripts\run.ps1 -SkipLiquid -SkipRun

.NOTES
Environment:
  HASKELL_AGENT_GHC  GHC version to require (default: 9.10.3).
#>
[CmdletBinding()]
param(
  [switch]$SkipInstall,
  [switch]$SkipLiquid,
  [switch]$SkipRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$GhcVersion = if ($env:HASKELL_AGENT_GHC) { $env:HASKELL_AGENT_GHC } else { '9.10.3' }
$RootDir = Split-Path -Parent $PSScriptRoot
$CallerDir = (Get-Location).Path
$PackageName = 'haskell-agent'
$Sources = @('packages', 'tests', 'bench')
$LiquidProject = 'cabal.project.liquid'
$LiquidBuildDir = 'dist-newstyle/liquid'
$LiquidTargets = @('lib:kernel', 'lib:identity', 'lib:chat')

function Step([string]$Message) {
  Write-Host ''
  Write-Host "==> $Message"
}

function Fail([string]$Message) {
  [Console]::Error.WriteLine("error: $Message")
  exit 1
}

function Has([string]$Name) {
  [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue)
}

function Invoke-Tool {
  param(
    [Parameter(Mandatory)][string]$Name,
    [Parameter(ValueFromRemainingArguments)][string[]]$Arguments
  )
  & $Name @Arguments
  if ($LASTEXITCODE -ne 0) {
    Fail "'$Name $($Arguments -join ' ')' failed with exit code $LASTEXITCODE"
  }
}

function Invoke-LiquidCabal {
  param(
    [Parameter(Mandatory)][string]$Command,
    [Parameter(ValueFromRemainingArguments)][string[]]$Arguments
  )
  Invoke-Tool cabal $Command "--project-file=$LiquidProject" "--builddir=$LiquidBuildDir" @Arguments
}

function Require-Toolchain {
  if (-not (Has ghc)) { Fail 'ghc is not installed; see https://www.haskell.org/ghcup/' }
  if (-not (Has cabal)) { Fail 'cabal is not installed; see https://www.haskell.org/ghcup/' }
  $found = (& ghc --numeric-version).Trim()
  if ($found -ne $GhcVersion) {
    Fail "GHC $GhcVersion is required but $found is active; run 'ghcup install ghc $GhcVersion' and 'ghcup set ghc $GhcVersion', or set HASKELL_AGENT_GHC"
  }
}

function Require-Solver {
  if (Has z3) { return }
  Fail "z3 is not installed (LiquidHaskell needs it); download it from https://github.com/Z3Prover/z3/releases and add its bin directory to PATH, or pass -SkipLiquid"
}

function Install-Tool([string]$Name) {
  if (Has $Name) { return }
  Step "Installing $Name"
  Invoke-Tool cabal install $Name --overwrite-policy=always
  if (-not (Has $Name)) {
    Fail "$Name was installed but is not on PATH; add cabal's bin directory to PATH"
  }
}

function Install-Dependencies {
  Step "Installing dependencies for GHC $GhcVersion"
  Invoke-Tool cabal update
  Install-Tool fourmolu
  Install-Tool hlint
  Invoke-Tool cabal build all --only-dependencies --enable-tests --enable-benchmarks
}

function Install-LiquidDependencies {
  Step 'Installing LiquidHaskell (the first build takes a while)'
  Invoke-LiquidCabal build @LiquidTargets --only-dependencies
}

function Format-Code {
  Step 'Formatting'
  if (-not (Has fourmolu)) { Fail "fourmolu is not installed; run 'cabal install fourmolu'" }
  Invoke-Tool fourmolu --quiet --mode inplace @Sources
  Invoke-Tool fourmolu --quiet --mode check @Sources
}

function Lint-Code {
  Step 'Linting'
  if (-not (Has hlint)) { Fail "hlint is not installed; run 'cabal install hlint'" }
  Invoke-Tool hlint @Sources
}

function Verify-Code {
  Step "Verifying $($LiquidTargets -join ' ') with LiquidHaskell"
  Require-Solver
  Invoke-LiquidCabal build @LiquidTargets
}

function Build-Code {
  Step 'Building'
  Invoke-Tool cabal build all --enable-tests --enable-benchmarks
}

function Test-Code {
  Step 'Testing'
  Invoke-Tool cabal test all
}

function Run-Application {
  if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
    Step 'Skipping the terminal UI (not an interactive terminal)'
    return
  }
  Step "Opening the $PackageName terminal UI"
  $executable = (& cabal list-bin "exe:$PackageName").Trim()
  if ($LASTEXITCODE -ne 0) { Fail "could not locate the $PackageName executable" }
  Set-Location $CallerDir
  & $executable
  $script:ExitCode = $LASTEXITCODE
}

$ExitCode = 0
Push-Location $RootDir
try {
  Require-Toolchain
  if (-not $SkipLiquid) { Require-Solver }
  if (-not $SkipInstall) {
    Install-Dependencies
    if (-not $SkipLiquid) { Install-LiquidDependencies }
  }
  Format-Code
  Lint-Code
  if (-not $SkipLiquid) { Verify-Code }
  Build-Code
  Test-Code
  if (-not $SkipRun) { Run-Application }
}
finally {
  Pop-Location
}
exit $ExitCode
