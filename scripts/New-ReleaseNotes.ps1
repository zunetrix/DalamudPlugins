#Requires -Version 7
<#
.SYNOPSIS
Release notes: the changelog, then a compare link to the previous release of the same channel.

.DESCRIPTION
Used instead of GitHub's generated notes, which list pull requests only (direct commits are missing)
and, on a channel's first release or a prerelease base, every pull request since the repository began.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Repository,
    [Parameter(Mandatory)][string]$Tag,
    [string]$PreviousTag = '',
    [string]$Changelog = ''
)

$parts = @()
if ($Changelog.Trim()) {
    $parts += $Changelog.Trim()
}
if ($PreviousTag) {
    $parts += "**Full Changelog**: https://github.com/$Repository/compare/$PreviousTag...$Tag"
}
$parts -join "`n`n"
