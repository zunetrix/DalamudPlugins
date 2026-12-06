#Requires -Version 7
<#
.SYNOPSIS
Maps a release tag to its channel in a plugin's release.json.

.DESCRIPTION
Tags are v<major>.<minor>.<build>.<revision>, optionally followed by a channel suffix such as -alpha.
The suffix selects the channel whose tagSuffix matches it ("" for the plain tag).

release.json, at the root of the plugin repository:
{
  "project": "Plugin/Plugin.csproj",
  "channels": [
    { "name": "Beta", "tagSuffix": "", "configuration": "Beta", "internalName": "MyPlugin",
      "title": "My Plugin", "prerelease": false }
  ]
}
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Tag,
    [Parameter(Mandatory)][string]$ConfigPath,
    # Tags of the repository; the highest one of the same channel below Tag becomes PreviousTag.
    [string[]]$ExistingTags = @()
)

$ErrorActionPreference = 'Stop'

if ($Tag -notmatch '^v(?<version>\d+\.\d+\.\d+\.\d+)(?<suffix>-[0-9A-Za-z]+)?$') {
    throw "Tag '$Tag' is not a release tag (expected v1.2.3.4 or v1.2.3.4-<channel>)."
}
$version = $Matches['version']
$suffix = [string]$Matches['suffix']

$config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
$channel = $config.channels | Where-Object { [string]$_.tagSuffix -eq $suffix } | Select-Object -First 1
if (-not $channel) {
    throw "No channel in $ConfigPath has tagSuffix '$suffix' (tag '$Tag')."
}

$previousTag = ''
$sameChannel = '^v(\d+\.\d+\.\d+\.\d+)' + [regex]::Escape($suffix) + '$'
$previous = $ExistingTags |
    Where-Object { $_ -match $sameChannel -and [version]$Matches[1] -lt [version]$version } |
    Sort-Object { [version]($_ -replace '^v' -replace '-.*$') } -Descending |
    Select-Object -First 1
if ($previous) { $previousTag = $previous }

[pscustomobject]@{
    Tag           = $Tag
    PreviousTag   = $previousTag
    Version       = $version
    Channel       = [string]$channel.name
    Configuration = [string]$channel.configuration
    InternalName  = [string]$channel.internalName
    Title         = [string]$channel.title
    Prerelease    = [bool]$channel.prerelease
    Project       = [string]$config.project
    ZipName       = "$($channel.internalName)-$version.zip"
}
