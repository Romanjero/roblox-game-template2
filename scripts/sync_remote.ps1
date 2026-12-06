# Checks GitHub manifest.json and pulls updated core bundles if remote version is newer
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$localManifestPath = Join-Path $root 'manifest.json'
$localManifest = Get-Content $localManifestPath -Raw | ConvertFrom-Json

if ([string]::IsNullOrWhiteSpace($localManifest.remoteManifestUrl)) {
    Write-Output "STATUS=NO_REMOTE"
    exit 0
}

$remoteManifest = Invoke-RestMethod -Uri $localManifest.remoteManifestUrl -TimeoutSec 15
$localVer = [Version]$localManifest.version
$remoteVer = [Version]$remoteManifest.version

if ($remoteVer -le $localVer) {
    Write-Output "STATUS=UP_TO_DATE LOCAL=$($localManifest.version) REMOTE=$($remoteManifest.version)"
    exit 0
}

$base = $localManifest.remoteBaseUrl.TrimEnd('/')
$filesToSync = @(
    'manifest.json',
    'SKILL.md',
    'scripts/install_core_libs.luau',
    'scripts/update_core.luau',
    'scripts/install_game_scaffold.luau'
)

foreach ($rel in $filesToSync) {
    $dest = Join-Path $root ($rel -replace '/', '\')
    $url = "$base/$rel"
    Invoke-WebRequest -Uri $url -OutFile $dest -TimeoutSec 20
}

Write-Output "STATUS=UPDATED FROM=$($localManifest.version) TO=$($remoteManifest.version)"
