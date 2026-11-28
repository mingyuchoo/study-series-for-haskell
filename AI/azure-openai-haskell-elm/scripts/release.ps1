[CmdletBinding()]
param(
    [string]$ImageTag
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$root = Split-Path -Parent $PSScriptRoot
$projectName = Split-Path -Leaf $root
if ([string]::IsNullOrEmpty($ImageTag)) {
    $ImageTag = "${projectName}:latest"
}

$docker = Get-Command docker -CommandType Application -ErrorAction SilentlyContinue |
    Select-Object -First 1
if (-not $docker) {
    throw 'Required command not found: docker'
}

& (Join-Path $PSScriptRoot 'run.ps1') -Check

Write-Host "`n==> Building Docker image $ImageTag"
$dockerfile = Join-Path $root 'docker/Dockerfile'
& $docker.Source build --build-arg "PROJECT_NAME=$projectName" --tag $ImageTag --file $dockerfile $root
if ($LASTEXITCODE -ne 0) {
    throw "Docker build failed with exit code $LASTEXITCODE."
}
