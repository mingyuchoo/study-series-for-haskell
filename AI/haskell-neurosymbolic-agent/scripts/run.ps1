#!/usr/bin/env pwsh

<#
.SYNOPSIS
Installs dependencies, formats, lints, builds, verifies and tests haskell-agent, then runs it.

.DESCRIPTION
The PowerShell twin of scripts/run.sh. It needs PowerShell 7 or later.

The terminal UI depends on the unix package, so on Windows (or with -Portable)
only the portable packages are built, verified and tested, and the UI is not
opened. Use WSL to run the application itself on Windows.

.PARAMETER InstallTools
Install missing tools first: GHC and cabal (through ghcup), fourmolu and hlint
(through cabal) and z3 (through winget, brew, apt-get, dnf or pacman, which may
ask for elevated rights).

.PARAMETER SkipInstall
Do not update the package index or build dependencies.

.PARAMETER SkipVerify
Do not verify the refinement types with LiquidHaskell.

.PARAMETER SkipRun
Stop after the tests.

.PARAMETER Portable
Leave out the packages that need a Unix system. Always on under Windows.

.EXAMPLE
scripts/run.ps1

.EXAMPLE
scripts/run.ps1 -InstallTools

.EXAMPLE
scripts/run.ps1 -SkipInstall -SkipVerify -SkipRun
#>
[CmdletBinding()]
param(
  [switch]$InstallTools,
  [switch]$SkipInstall,
  [switch]$SkipVerify,
  [switch]$SkipRun,
  [switch]$Portable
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
$VerifiedLibraries = @(
  'lib:haskell-agent-kernel'
  'lib:haskell-agent-identity'
  'lib:haskell-agent-chat'
  'lib:haskell-agent-reasoning'
)
$PortablePackages = @(
  'haskell-agent-kernel'
  'haskell-agent-identity'
  'haskell-agent-chat'
  'haskell-agent-reasoning'
  'haskell-agent-protocol'
  'haskell-agent-application'
  'haskell-agent-presentation'
  'haskell-agent-testkit'
  'haskell-agent-architecture'
)
$OnWindows = [System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
  [System.Runtime.InteropServices.OSPlatform]::Windows)
$PortableOnly = $Portable -or $OnWindows
[string[]]$Targets = if ($PortableOnly) { $PortablePackages } else { @('all') }
[string[]]$TestTargets = $Targets | Where-Object { $_ -ne 'haskell-agent-testkit' }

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
  $tool = $args[0]
  $arguments = @($args | Select-Object -Skip 1)
  & $tool @arguments
  if ($LASTEXITCODE -ne 0) {
    Fail "$tool exited with status $LASTEXITCODE"
  }
}

function Invoke-LiquidCabal {
  $command = $args[0]
  $arguments = @($args | Select-Object -Skip 1)
  Invoke-Tool cabal $command --project-file $LiquidProject --builddir $LiquidBuildDir @arguments
}

function Get-SolverHint {
  if ($OnWindows) { "run 'winget install Microsoft.Z3'" }
  elseif ($IsMacOS) { "run 'brew install z3'" }
  else { "run 'sudo apt-get install z3' (or your distribution's equivalent)" }
}

function Install-Solver {
  if ($OnWindows -and (Has winget)) { Invoke-Tool winget install --exact --id Microsoft.Z3 }
  elseif (Has brew) { Invoke-Tool brew install z3 }
  elseif (Has apt-get) { Invoke-Tool sudo apt-get install --yes z3 }
  elseif (Has dnf) { Invoke-Tool sudo dnf install --assumeyes z3 }
  elseif (Has pacman) { Invoke-Tool sudo pacman -S --noconfirm z3 }
  else { Fail 'no supported package manager found; install z3 from https://github.com/Z3Prover/z3/releases' }
}

function Install-Tools {
  Step 'Installing missing tools'
  $ghcMissing = -not (Has ghc) -or ((& ghc --numeric-version) -ne $GhcVersion)
  if (($ghcMissing -or -not (Has cabal)) -and -not (Has ghcup)) {
    Fail 'ghcup is not installed; see https://www.haskell.org/ghcup/'
  }
  if ($ghcMissing) { Invoke-Tool ghcup install ghc $GhcVersion --set }
  if (-not (Has cabal)) { Invoke-Tool ghcup install cabal }
  if (-not ((Has fourmolu) -and (Has hlint))) { Invoke-Tool cabal update }
  if (-not (Has fourmolu)) { Invoke-Tool cabal install fourmolu --overwrite-policy=always }
  if (-not (Has hlint)) { Invoke-Tool cabal install hlint --overwrite-policy=always }
  if (-not $SkipVerify -and -not (Has z3)) { Install-Solver }
}

function Assert-Toolchain {
  if (-not (Has ghc)) { Fail 'ghc is not installed; see https://www.haskell.org/ghcup/' }
  if (-not (Has cabal)) { Fail 'cabal is not installed; see https://www.haskell.org/ghcup/' }
  $found = & ghc --numeric-version
  if ($found -ne $GhcVersion) {
    Fail "GHC $GhcVersion is required but $found is active; run 'ghcup install ghc $GhcVersion && ghcup set ghc $GhcVersion' or set HASKELL_AGENT_GHC"
  }
}

function Install-Dependencies {
  Step "Installing dependencies for GHC $GhcVersion"
  Invoke-Tool cabal update
  Invoke-Tool cabal build @Targets --only-dependencies --enable-tests --enable-benchmarks
}

function Install-Verifier {
  Step "Installing LiquidHaskell for GHC $GhcVersion"
  Invoke-LiquidCabal build @VerifiedLibraries --only-dependencies
}

function Format-Code {
  Step 'Formatting'
  if (-not (Has fourmolu)) { Fail "fourmolu is not installed; run 'cabal install fourmolu' or pass -InstallTools" }
  Invoke-Tool fourmolu --quiet --mode inplace @Sources
  Invoke-Tool fourmolu --quiet --mode check @Sources
}

function Test-Lint {
  Step 'Linting'
  if (-not (Has hlint)) { Fail "hlint is not installed; run 'cabal install hlint' or pass -InstallTools" }
  Invoke-Tool hlint @Sources
}

function Build-Code {
  Step 'Building'
  Invoke-Tool cabal build @Targets --enable-tests --enable-benchmarks
}

function Test-Refinements {
  Step 'Verifying refinement types with LiquidHaskell'
  if (-not (Has z3)) {
    Fail "z3 is not installed; $(Get-SolverHint), rerun with -InstallTools or pass -SkipVerify"
  }
  Invoke-LiquidCabal build @VerifiedLibraries
}

function Test-Code {
  Step 'Testing'
  Invoke-Tool cabal test @TestTargets
}

function Start-Application {
  if ($PortableOnly) {
    Step 'Skipping the terminal UI (it needs a Unix system; use WSL on Windows)'
    return
  }
  if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
    Step 'Skipping the terminal UI (not an interactive terminal)'
    return
  }
  Step "Opening the $PackageName terminal UI"
  $executable = & cabal list-bin "exe:$PackageName"
  if ($LASTEXITCODE -ne 0) { Fail 'could not locate the executable' }
  Set-Location $CallerDir
  & $executable
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if ($PSVersionTable.PSVersion.Major -lt 7) {
  Fail 'PowerShell 7 or later is required; see https://aka.ms/powershell'
}
if ($InstallTools) { Install-Tools }
Assert-Toolchain
Push-Location $RootDir
try {
  if (-not $SkipInstall) {
    Install-Dependencies
    if (-not $SkipVerify) { Install-Verifier }
  }
  Format-Code
  Test-Lint
  Build-Code
  if (-not $SkipVerify) { Test-Refinements }
  Test-Code
  if (-not $SkipRun) { Start-Application }
}
finally {
  Pop-Location
}
