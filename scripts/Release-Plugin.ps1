#Requires -Version 7
<#
.SYNOPSIS
Cuts a plugin release from this machine.

.DESCRIPTION
Default (tag mode): picks the next version, tags HEAD and pushes the tag. GitHub Actions
(plugin-release.yml) then builds the zip, creates the GitHub release and updates pluginmaster.json.

-Local (fallback when GitHub Actions is unavailable): builds here, creates the GitHub release with the
zip through the REST API, then commits and pushes pluginmaster.json in this repository. The workflow
that the new tag starts sees a published release that already has its zip and does nothing.

The next version is one revision above the highest of the published AssemblyVersion and the channel's
existing tags. A -Changelog becomes the annotated tag message, the release notes and the pluginmaster
Changelog; without one the pluginmaster Changelog is kept. The release notes end with a compare link to the
previous tag of the same channel.

-Local needs a token with contents write on the plugin repository: GITHUB_TOKEN, or a logged-in gh.

Plugin repositories call this through their own release.ps1, which passes RepoRoot and Channel.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [Parameter(Mandatory)][string]$Channel,
    [string]$Version = '',
    [string]$Changelog = '',
    [switch]$Local,
    # Shows what would happen; with -Local it also builds. Pushes and publishes nothing.
    [switch]$DryRun,
    [string]$ConfigPath = 'release.json'
)

$ErrorActionPreference = 'Stop'

$pluginsRepo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$pluginMasterPath = Join-Path $pluginsRepo 'pluginmaster.json'
$RepoRoot = (Resolve-Path $RepoRoot).Path

function Invoke-Git([string]$Dir, [string[]]$Arguments) {
    $output = & git -C $Dir @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "git $($Arguments -join ' ') failed in $Dir."
    }
    $output
}

function Stop-OrWarn([string]$Message) {
    if ($DryRun) { Write-Warning $Message } else { throw $Message }
}

function Get-GitHubRepository([string]$Dir) {
    $url = Invoke-Git $Dir @('remote', 'get-url', 'origin')
    if ($url -notmatch 'github\.com[:/](?<repo>[^/]+/[^/]+?)(\.git)?/?$') {
        throw "origin is not a GitHub repository: $url"
    }
    $Matches['repo']
}

function Get-GitHubToken {
    if ($env:GITHUB_TOKEN) { return $env:GITHUB_TOKEN }
    if (Get-Command gh -ErrorAction SilentlyContinue) {
        $token = & gh auth token 2>$null
        if ($LASTEXITCODE -eq 0 -and $token) { return $token.Trim() }
    }
    throw 'No GitHub token: set GITHUB_TOKEN or log in with gh auth login.'
}

# === channel ===
$config = Get-Content (Join-Path $RepoRoot $ConfigPath) -Raw | ConvertFrom-Json
$channelConfig = $config.channels | Where-Object { $_.name -eq $Channel } | Select-Object -First 1
if (-not $channelConfig) {
    throw "Channel '$Channel' not in $ConfigPath (have: $(($config.channels.name) -join ', '))."
}
$suffix = [string]$channelConfig.tagSuffix
$internalName = [string]$channelConfig.internalName
$repository = Get-GitHubRepository $RepoRoot

# === plugin repository: clean, and HEAD reachable from GitHub ===
Invoke-Git $RepoRoot @('fetch', 'origin', '--tags', '--quiet') | Out-Null
if (Invoke-Git $RepoRoot @('status', '--porcelain')) {
    Stop-OrWarn "$RepoRoot has uncommitted changes."
}
$head = (Invoke-Git $RepoRoot @('rev-parse', 'HEAD')).Trim()
if (-not (Invoke-Git $RepoRoot @('branch', '-r', '--contains', $head))) {
    Stop-OrWarn "HEAD $($head.Substring(0, 8)) is not pushed to origin."
}
foreach ($line in @(Invoke-Git $RepoRoot @('submodule', 'status'))) {
    if ($line -notmatch '^.(?<sha>[0-9a-f]{40}) (?<path>\S+)') { continue }
    $submodule = Join-Path $RepoRoot $Matches['path']
    $sha = $Matches['sha']
    Invoke-Git $submodule @('fetch', 'origin', '--quiet') | Out-Null
    if (-not (Invoke-Git $submodule @('branch', '-r', '--contains', $sha))) {
        Stop-OrWarn "Submodule $($Matches['path']) is pinned to $($sha.Substring(0, 8)), which is not pushed."
    }
}

# === version ===
Invoke-Git $pluginsRepo @('pull', '--ff-only', '--quiet') | Out-Null
if (-not $Version) {
    $entry = (Get-Content $pluginMasterPath -Raw | ConvertFrom-Json) |
        Where-Object { $_.InternalName -eq $internalName } | Select-Object -First 1
    $candidates = @()
    if ($entry) { $candidates += [version]$entry.AssemblyVersion }
    $tagPattern = '^v(\d+\.\d+\.\d+\.\d+)' + [regex]::Escape($suffix) + '$'
    foreach ($existing in @(Invoke-Git $RepoRoot @('tag', '-l', 'v*'))) {
        if ($existing -match $tagPattern) { $candidates += [version]$Matches[1] }
    }
    if (-not $candidates) {
        throw "No published version or tag for $internalName; pass -Version."
    }
    $latest = $candidates | Sort-Object -Descending | Select-Object -First 1
    $Version = '{0}.{1}.{2}.{3}' -f $latest.Major, $latest.Minor, $latest.Build, ($latest.Revision + 1)
}
$tag = "v$Version$suffix"
if ((Invoke-Git $RepoRoot @('tag', '-l', $tag)) -or (Invoke-Git $RepoRoot @('ls-remote', '--tags', 'origin', "refs/tags/$tag"))) {
    throw "Tag $tag already exists."
}

Write-Host "Release: $($channelConfig.title) $Version ($tag) from $($head.Substring(0, 8))" -ForegroundColor Cyan

# === tag mode: GitHub Actions does the rest ===
if (-not $Local) {
    if ($DryRun) {
        Write-Host "Dry run: would tag $tag and push it to $repository."
        return
    }
    if ($Changelog.Trim()) {
        Invoke-Git $RepoRoot @('tag', '-a', $tag, '-m', $Changelog.Trim(), $head) | Out-Null
    }
    else {
        Invoke-Git $RepoRoot @('tag', $tag, $head) | Out-Null
    }
    Invoke-Git $RepoRoot @('push', 'origin', "refs/tags/$tag") | Out-Null
    Write-Host "Tag $tag pushed. Build: https://github.com/$repository/actions" -ForegroundColor Green
    return
}

# === local mode: build, release, pluginmaster ===
$outDir = Join-Path ([IO.Path]::GetTempPath()) 'plugin-release' "$internalName-$Version"
$build = & (Join-Path $PSScriptRoot 'Build-Plugin.ps1') -RepoRoot $RepoRoot -Project $config.project `
    -Configuration $channelConfig.configuration -InternalName $internalName -Version $Version -OutDir $outDir
$zipName = Split-Path $build.ZipPath -Leaf
$downloadUrl = "https://github.com/$repository/releases/download/$tag/$zipName"

if ($DryRun) {
    Write-Host "Dry run: built $($build.ZipPath)."
    Write-Host "Would release $tag on $repository and point $internalName at $downloadUrl."
    return
}

$headers = @{
    Authorization          = "Bearer $(Get-GitHubToken)"
    Accept                 = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
}
$api = "https://api.github.com/repos/$repository/releases"

# A draft creates no tag, so the workflow only starts once the release is complete.
$meta = & (Join-Path $PSScriptRoot 'Resolve-ReleaseTag.ps1') -Tag $tag -ConfigPath (Join-Path $RepoRoot $ConfigPath) `
    -ExistingTags @(Invoke-Git $RepoRoot @('tag', '-l', 'v*'))
$notes = & (Join-Path $PSScriptRoot 'New-ReleaseNotes.ps1') -Repository $repository -Tag $tag `
    -PreviousTag $meta.PreviousTag -Changelog $Changelog
$release = Invoke-RestMethod -Method Post -Uri $api -Headers $headers -ContentType 'application/json' -Body (@{
        tag_name         = $tag
        target_commitish = $head
        name             = "$($channelConfig.title) $Version"
        body             = $notes
        draft            = $true
        prerelease       = [bool]$channelConfig.prerelease
    } | ConvertTo-Json)
try {
    $uploadUri = "https://uploads.github.com/repos/$repository/releases/$($release.id)/assets?name=$zipName"
    Invoke-RestMethod -Method Post -Uri $uploadUri -Headers $headers -ContentType 'application/zip' -InFile $build.ZipPath | Out-Null
    Invoke-RestMethod -Method Patch -Uri "$api/$($release.id)" -Headers $headers -ContentType 'application/json' `
        -Body (@{ draft = $false } | ConvertTo-Json) | Out-Null
}
catch {
    Invoke-RestMethod -Method Delete -Uri "$api/$($release.id)" -Headers $headers -ErrorAction SilentlyContinue | Out-Null
    throw
}
Invoke-Git $RepoRoot @('fetch', 'origin', '--tags', '--quiet') | Out-Null
Write-Host "Released: https://github.com/$repository/releases/tag/$tag" -ForegroundColor Green

& (Join-Path $PSScriptRoot 'Update-PluginMaster.ps1') -InternalName $internalName -Version $Version `
    -DownloadUrl $downloadUrl -Changelog $Changelog -DalamudApiLevel $build.DalamudApiLevel -PluginMasterPath $pluginMasterPath
Invoke-Git $pluginsRepo @('add', 'pluginmaster.json') | Out-Null
Invoke-Git $pluginsRepo @('commit', '-m', "Publish $internalName $Version", '--quiet') | Out-Null
& git -C $pluginsRepo push origin HEAD:main --quiet
if ($LASTEXITCODE -ne 0) {
    Invoke-Git $pluginsRepo @('pull', '--rebase', '--quiet', 'origin', 'main') | Out-Null
    Invoke-Git $pluginsRepo @('push', 'origin', 'HEAD:main', '--quiet') | Out-Null
}
Write-Host "pluginmaster.json pushed." -ForegroundColor Green
