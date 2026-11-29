$ErrorActionPreference = 'Stop'
$serverScript = Join-Path $PSScriptRoot 'serve.py'

if ($env:OS -eq 'Windows_NT') {
    $launcher = Get-Command py -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue
    if ($launcher) {
        & $launcher.Source -3 $serverScript
        exit $LASTEXITCODE
    }
    $pythonName = 'python'
} else {
    $pythonName = 'python3'
}

$python = Get-Command $pythonName -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue
if (-not $python) {
    throw "Python 3 is required. Install it and make $pythonName available on PATH."
}

& $python.Source $serverScript
exit $LASTEXITCODE
