<#
Builds the DMG addon.

  1. Stages the addon files (the .toc and every file it lists) in builds\DMG
  2. Zips them to dist\DMG-<version>.zip for distribution
  3. Mirrors the staged folder into the WoW AddOns folder

Usage:
  .\build.ps1                  build and deploy
  .\build.ps1 -NoDeploy        build only
  .\build.ps1 -AddOnsPath "D:\Other\AddOns"
#>
[CmdletBinding()]
param(
    [string]$AddOnsPath = "X:\World of Warcraft\_forever_\Interface\AddOns",
    [switch]$NoDeploy
)

$ErrorActionPreference = "Stop"

$name      = "DMG"
$root      = $PSScriptRoot
$tocPath   = Join-Path $root "$name.toc"
$buildsDir = Join-Path $root "builds"
$distDir   = Join-Path $root "dist"
$stageDir  = Join-Path $buildsDir $name

if (-not (Test-Path $tocPath)) { throw "Missing $tocPath" }

# Version and file list come from the toc so they never drift.
$tocLines = Get-Content $tocPath
$versionLine = $tocLines | Where-Object { $_ -match '^##\s*Version:\s*(.+)$' } | Select-Object -First 1
$version = if ($versionLine -match '^##\s*Version:\s*(.+)$') { $Matches[1].Trim() } else { "dev" }

$files = @("$name.toc")
foreach ($line in $tocLines) {
    $entry = $line.Trim()
    if ($entry -eq "" -or $entry.StartsWith("#")) { continue }
    $files += $entry
}

# Media (textures) is not listed in the toc, so add everything under Media\.
$mediaDir = Join-Path $root "Media"
if (Test-Path $mediaDir) {
    foreach ($media in Get-ChildItem $mediaDir -Recurse -File) {
        $files += $media.FullName.Substring($root.Length).TrimStart('\', '/')
    }
}

# Addon icon (IconTexture) lives at the root and is not listed in the toc.
foreach ($extra in @("logo.png", "logo.tga")) {
    if (Test-Path (Join-Path $root $extra)) { $files += $extra }
}

# Stage
if (Test-Path $stageDir) { Remove-Item $stageDir -Recurse -Force }
New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

foreach ($file in $files) {
    $src = Join-Path $root $file
    if (-not (Test-Path $src)) { throw "File listed in toc is missing: $file" }
    $dest = Join-Path $stageDir $file
    New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
    Copy-Item $src $dest -Force
}
Write-Host "Staged $($files.Count) files in $stageDir"

# Distribution zip (forward slash entry names, addon folder at the zip root)
if (-not (Test-Path $distDir)) { New-Item -ItemType Directory -Path $distDir -Force | Out-Null }
$zipPath = Join-Path $distDir "$name-$version.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in Get-ChildItem $stageDir -Recurse -File) {
        $relative = $file.FullName.Substring($stageDir.Length).TrimStart('\', '/').Replace('\', '/')
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $file.FullName, "$name/$relative",
            [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
}
finally {
    $zip.Dispose()
}
Write-Host "Created $zipPath"

# Deploy
if ($NoDeploy) {
    Write-Host "Skipped deploy (-NoDeploy)"
    return
}

if (-not (Test-Path $AddOnsPath)) {
    throw "AddOns folder not found: $AddOnsPath (is the X: drive available?)"
}

$target = Join-Path $AddOnsPath $name
if (Test-Path $target) { Remove-Item $target -Recurse -Force }
Copy-Item $stageDir $target -Recurse -Force
Write-Host "Deployed to $target"
