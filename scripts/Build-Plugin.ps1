#Requires -Version 7
<#
.SYNOPSIS
Builds a Dalamud plugin at a given version and copies its packaged zip to OutDir.

.DESCRIPTION
Runs dotnet build with -p:Version, so the version comes from the release tag and not from the csproj.
DalamudPackager writes bin/<Configuration>/<InternalName>/latest.zip and <InternalName>.json; that
folder is cleared first so a failed packaging step cannot ship an old zip.
Returns the zip path, the manifest path and the manifest's DalamudApiLevel.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][string]$Configuration,
    [Parameter(Mandatory)][string]$InternalName,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$OutDir,
    # Folder holding Dalamud.dll; the csproj default (XIVLauncher dev hooks) is used when empty.
    [string]$DalamudLibPath = ''
)

$ErrorActionPreference = 'Stop'

$projectPath = Join-Path $RepoRoot $Project
$packDir = Join-Path (Split-Path $projectPath -Parent) 'bin' $Configuration $InternalName
if (Test-Path $packDir) {
    Remove-Item $packDir -Recurse -Force
}

$buildArgs = @('build', $projectPath, '-c', $Configuration, "-p:Version=$Version", '--nologo')
if ($DalamudLibPath) {
    $buildArgs += "-p:DalamudLibPath=$($DalamudLibPath.TrimEnd('\', '/'))/"
}
# Out-Host keeps the build log out of this script's output, which callers capture.
& dotnet @buildArgs | Out-Host
if ($LASTEXITCODE -ne 0) {
    throw "dotnet build failed ($LASTEXITCODE)."
}

$zip = Join-Path $packDir 'latest.zip'
$manifest = Join-Path $packDir "$InternalName.json"
foreach ($file in @($zip, $manifest)) {
    if (-not (Test-Path $file)) {
        throw "Packaged file not found: $file"
    }
}

$manifestData = Get-Content $manifest -Raw | ConvertFrom-Json
if ([string]$manifestData.AssemblyVersion -ne $Version) {
    throw "Manifest version $($manifestData.AssemblyVersion) does not match $Version."
}

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$outZip = Join-Path $OutDir "$InternalName-$Version.zip"
$outManifest = Join-Path $OutDir "$InternalName.json"
Copy-Item $zip $outZip -Force
Copy-Item $manifest $outManifest -Force

[pscustomobject]@{
    ZipPath         = $outZip
    ManifestPath    = $outManifest
    DalamudApiLevel = [int]$manifestData.DalamudApiLevel
}
