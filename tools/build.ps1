# Builds the Mod Portal zip from the last commit: dist/fac_tracker_<version>.zip
# containing a single folder fac_tracker_<version>/ with info.json at its top.
# Files marked export-ignore in .gitattributes (spec, tools, git files) are left out.
#
# Usage, from anywhere:   powershell -ExecutionPolicy Bypass -File tools\build.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$info = Get-Content -Raw info.json | ConvertFrom-Json
$name = "$($info.name)_$($info.version)"

$dirty = git status --porcelain
if ($dirty) {
    Write-Host "Uncommitted changes. Commit first, the zip is built from the last commit:" -ForegroundColor Yellow
    Write-Host $dirty
    exit 1
}

if (-not (Select-String -Path changelog.txt -SimpleMatch "Version: $($info.version)" -Quiet)) {
    Write-Host "changelog.txt has no entry for version $($info.version)." -ForegroundColor Yellow
    exit 1
}

New-Item -ItemType Directory -Force dist | Out-Null
$zip = Join-Path "dist" "$name.zip"
if (Test-Path $zip) { Remove-Item $zip }
git archive --format=zip --prefix="$name/" -o $zip HEAD
if ($LASTEXITCODE -ne 0) { throw "git archive failed" }

Write-Host "Built $zip" -ForegroundColor Green
