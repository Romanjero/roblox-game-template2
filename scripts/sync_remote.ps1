# Checks GitHub (via git fetch or raw manifest.json) and pulls updated core if remote version is newer
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$localManifestPath = Join-Path $root 'manifest.json'
$localManifest = Get-Content $localManifestPath -Raw | ConvertFrom-Json
$localVer = [Version]$localManifest.version

# Strategy 1: Git sync (works for both private and public repos)
if (Test-Path (Join-Path $root '.git')) {
    Push-Location $root
    try {
        git fetch origin main --quiet 2>$null
        if ($LASTEXITCODE -eq 0) {
            $remoteJson = git show origin/main:manifest.json 2>$null
            if ($LASTEXITCODE -eq 0 -and $remoteJson) {
                $remoteManifest = ($remoteJson -join "`n") | ConvertFrom-Json
                $remoteVer = [Version]$remoteManifest.version
                if ($remoteVer -gt $localVer) {
                    git pull --ff-only origin main --quiet
                    Write-Output "STATUS=UPDATED_GIT FROM=$($localManifest.version) TO=$($remoteManifest.version)"
                    exit 0
                }
                Write-Output "STATUS=UP_TO_DATE_GIT LOCAL=$($localManifest.version) REMOTE=$($remoteManifest.version)"
                exit 0
            }
        }
    } finally {
        Pop-Location
    }
}

# Strategy 2: Public raw.githubusercontent.com fallback (for installs without .git)
if ([string]::IsNullOrWhiteSpace($localManifest.remoteManifestUrl)) {
    Write-Output "STATUS=NO_REMOTE LOCAL=$($localManifest.version)"
    exit 0
}

try {
    $remoteManifest = Invoke-RestMethod -Uri $localManifest.remoteManifestUrl -TimeoutSec 15
    $remoteVer = [Version]$remoteManifest.version
    if ($remoteVer -le $localVer) {
        Write-Output "STATUS=UP_TO_DATE_HTTP LOCAL=$($localManifest.version) REMOTE=$($remoteManifest.version)"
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
        Invoke-WebRequest -Uri "$base/$rel" -OutFile $dest -TimeoutSec 20
    }
    Write-Output "STATUS=UPDATED_HTTP FROM=$($localManifest.version) TO=$($remoteManifest.version)"
} catch {
    Write-Output "STATUS=OFFLINE LOCAL=$($localManifest.version) ERR=$($_.Exception.Message)"
}
