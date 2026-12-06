#Requires -Version 7
<#
.SYNOPSIS
Points one pluginmaster.json entry at a new release.

.DESCRIPTION
Sets AssemblyVersion, both download links and LastUpdate for the entry whose InternalName matches.
Changelog and DalamudApiLevel change only when given. Refuses a version that is not newer than the
current one unless -Force, because Dalamud never offers a lower version as an update.
Used by the plugin-release workflow and by Release-Plugin.ps1 -Local.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InternalName,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$DownloadUrl,
    [string]$Changelog = '',
    [int]$DalamudApiLevel = 0,
    [string]$PluginMasterPath = (Join-Path $PSScriptRoot '..' 'pluginmaster.json'),
    [switch]$SkipUrlCheck,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if (-not $SkipUrlCheck) {
    try {
        Invoke-WebRequest -Uri $DownloadUrl -Method Head -MaximumRedirection 10 | Out-Null
    }
    catch {
        throw "Download URL is not reachable: $DownloadUrl ($($_.Exception.Message))"
    }
}

$path = (Resolve-Path $PluginMasterPath).Path
$entries = @(Get-Content $path -Raw | ConvertFrom-Json)
$entry = $entries | Where-Object { $_.InternalName -eq $InternalName } | Select-Object -First 1
if (-not $entry) {
    throw "InternalName '$InternalName' not found in $path"
}

$previous = [string]$entry.AssemblyVersion
if (-not $Force -and $previous -and ([version]$Version -le [version]$previous)) {
    throw "$InternalName $Version is not newer than the published $previous (use -Force to override)."
}

function Set-Field([object]$Target, [string]$Name, [object]$Value) {
    if ($Target.PSObject.Properties[$Name]) {
        $Target.$Name = $Value
    }
    else {
        $Target | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
}

Set-Field $entry 'AssemblyVersion' $Version
Set-Field $entry 'DownloadLinkInstall' $DownloadUrl
Set-Field $entry 'DownloadLinkUpdate' $DownloadUrl
Set-Field $entry 'LastUpdate' ([string][DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
if ($Changelog.Trim()) {
    Set-Field $entry 'Changelog' $Changelog.Trim()
}
if ($DalamudApiLevel -gt 0) {
    Set-Field $entry 'DalamudApiLevel' $DalamudApiLevel
}

$json = ConvertTo-Json -InputObject $entries -Depth 20
[IO.File]::WriteAllText($path, $json + "`n", [Text.UTF8Encoding]::new($false))

Write-Host "pluginmaster.json: $InternalName $previous -> $Version"
