# Installs what is missing, then formats, lints, builds, tests and runs the server.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$OnWindows = $env:OS -eq 'Windows_NT'
$ComposeFile = 'docker/docker-compose.yaml'
$ServerArgs = $args

function Invoke-Stage {
    param(
        [string] $Command,
        [string[]] $Arguments
    )

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

function Test-Command {
    param([string] $Name)

    [bool] (Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue)
}

function Test-Port {
    param([int] $Port)

    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $client.Connect('127.0.0.1', $Port)
        return $true
    }
    catch {
        return $false
    }
    finally {
        $client.Dispose()
    }
}

function Add-ToPath {
    param([string] $Directory)

    $env:PATH = $Directory + [IO.Path]::PathSeparator + $env:PATH
}

# Picks up PATH entries added by an installer during this session (Windows only).
function Update-PathFromRegistry {
    if ($OnWindows) {
        $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $user = [Environment]::GetEnvironmentVariable('Path', 'User')
        $env:PATH = "$env:PATH;$machine;$user"
    }
}

# ---------------------------------------------------------------------------
# 1. Dependencies
# ---------------------------------------------------------------------------

function Install-Stack {
    if (Test-Command stack) { return }

    Write-Host 'Installing stack...'
    if (Test-Command ghcup) {
        Invoke-Stage ghcup @('install', 'stack')
    }
    elseif ($OnWindows -and (Test-Command winget)) {
        Invoke-Stage winget @(
            'install', '--exact', '--id', 'commercialhaskell.stack',
            '--accept-source-agreements', '--accept-package-agreements'
        )
        Update-PathFromRegistry
    }
    elseif (Test-Command brew) {
        Invoke-Stage brew @('install', 'haskell-stack')
    }
    else {
        throw 'stack not found. Install it from https://docs.haskellstack.org/ (or via GHCup) and rerun.'
    }

    if (-not (Test-Command stack)) {
        throw 'stack was installed but is not on PATH. Open a new shell and rerun.'
    }
}

# Homebrew's libpq is keg-only, so pg_config is not on PATH by default.
function Use-BrewLibpq {
    if (-not (Test-Command brew)) { return $false }

    foreach ($formula in 'libpq', 'postgresql') {
        $prefix = & brew --prefix $formula 2>$null
        if ($LASTEXITCODE -eq 0 -and $prefix -and (Test-Path -LiteralPath (Join-Path $prefix 'bin/pg_config'))) {
            Add-ToPath (Join-Path $prefix 'bin')
            $pkgConfig = Join-Path $prefix 'lib/pkgconfig'
            if ($env:PKG_CONFIG_PATH) {
                $env:PKG_CONFIG_PATH = $pkgConfig + [IO.Path]::PathSeparator + $env:PKG_CONFIG_PATH
            }
            else {
                $env:PKG_CONFIG_PATH = $pkgConfig
            }
            return $true
        }
    }
    return $false
}

# On Windows the build runs inside stack's MSYS2, so pg_config may live there.
function Test-PgConfig {
    if (Test-Command pg_config) { return $true }
    if (-not $OnWindows) { return $false }

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & stack exec -- pg_config --version *> $null
        return $LASTEXITCODE -eq 0
    }
    catch {
        return $false
    }
    finally {
        $ErrorActionPreference = $previous
    }
}

# postgresql-libpq needs pg_config to build.
function Install-Libpq {
    if (Test-PgConfig) { return }
    if (Use-BrewLibpq) { return }

    Write-Host 'Installing the PostgreSQL client library (libpq)...'
    if ($OnWindows) {
        Invoke-Stage stack @(
            'exec', '--', 'pacman', '-Sy', '--noconfirm', '--needed', 'mingw-w64-x86_64-postgresql'
        )
    }
    elseif (Test-Command brew) {
        Invoke-Stage brew @('install', 'libpq')
        $null = Use-BrewLibpq
    }

    if (-not (Test-PgConfig)) {
        throw 'pg_config not found. Install the PostgreSQL client library (libpq) and rerun.'
    }
}

function Install-HaskellTool {
    param([string] $Tool)

    if (Test-Command $Tool) { return }

    Write-Host "Installing $Tool..."
    $installed = $false
    if (Test-Command brew) {
        & brew install $Tool
        $installed = $LASTEXITCODE -eq 0
    }
    if (-not $installed) {
        Invoke-Stage stack @('install', $Tool)
    }

    if (-not (Test-Command $Tool)) {
        throw "$Tool was installed but is not on PATH."
    }
}

# Starts the compose service unless something already listens on its port.
function Start-Service-IfNeeded {
    param(
        [string] $Service,
        [int] $Port
    )

    if (Test-Port $Port) {
        Write-Host "Port $Port is already in use; using it for $Service."
        return
    }
    if (-not (Test-Command docker)) {
        throw "Nothing is listening on port $Port and docker is not installed. Start $Service yourself or install Docker, then rerun."
    }

    Write-Host "Starting $Service with Docker Compose..."
    Invoke-Stage docker @('compose', '-f', $ComposeFile, 'up', '-d', '--wait', $Service)
}

Push-Location -LiteralPath (Join-Path $PSScriptRoot '..')
try {
    Write-Host 'Installing dependencies...'
    # Where `stack install` puts executables.
    if ($OnWindows) {
        Add-ToPath (Join-Path $env:APPDATA 'local\bin')
    }
    else {
        Add-ToPath (Join-Path $HOME '.local/bin')
    }
    Install-Stack
    Install-Libpq
    foreach ($tool in 'fourmolu', 'stylish-haskell', 'hlint') {
        Install-HaskellTool $tool
    }
    Start-Service-IfNeeded postgres 5432
    Start-Service-IfNeeded redis 6379

    # -----------------------------------------------------------------------
    # 2. Format
    # -----------------------------------------------------------------------

    Write-Host 'Formatting Haskell sources...'
    $files = @(
        Get-Item -LiteralPath 'Setup.hs'
        Get-ChildItem -LiteralPath 'src', 'app', 'test' -Recurse -File -Filter '*.hs'
    )
    foreach ($file in $files) {
        Invoke-Stage fourmolu @('--mode', 'inplace', '--config', 'fourmolu.yaml', $file.FullName)
        Invoke-Stage stylish-haskell @('-c', '.stylish-haskell.yaml', '-i', $file.FullName)
    }

    # -----------------------------------------------------------------------
    # 3. Lint
    # -----------------------------------------------------------------------

    Write-Host 'Linting Haskell sources...'
    Invoke-Stage hlint @('--no-exit-code', 'Setup.hs', 'src', 'app', 'test')

    # -----------------------------------------------------------------------
    # 4. Build
    # -----------------------------------------------------------------------

    Write-Host 'Building...'
    Invoke-Stage stack @('build')

    # -----------------------------------------------------------------------
    # 5. Test
    # -----------------------------------------------------------------------

    Write-Host 'Running tests against local PostgreSQL and Redis (the tests flush Redis)...'
    Invoke-Stage stack @('test', '--rerun-tests')

    # -----------------------------------------------------------------------
    # 6. Run
    # -----------------------------------------------------------------------

    Write-Host 'Starting the server...'
    Invoke-Stage stack (@('exec', 'run-server', '--') + $ServerArgs)
}
finally {
    Pop-Location
}
