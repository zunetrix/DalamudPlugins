# DalamudPlugins
DalamudPlugins

Add Custom Repo:
[https://raw.githubusercontent.com/zunetrix/DalamudPlugins/main/pluginmaster.json](https://raw.githubusercontent.com/zunetrix/DalamudPlugins/main/pluginmaster.json)
```
https://raw.githubusercontent.com/zunetrix/DalamudPlugins/main/pluginmaster.json
```

## Publishing a plugin

Binaries live in the GitHub releases of each plugin repository; this repository only holds
`pluginmaster.json`, whose download links point at those release assets.

A release is a tag on the plugin repository: `v1.15.0.176`, or `v1.15.0.176-alpha` for another channel.
The plugin's `release.json` maps each tag suffix to a build configuration and a pluginmaster entry.

### From GitHub Actions (normal path)

In the plugin repository:

```powershell
./release.ps1                                   # next version on the default channel
./release.ps1 -Channel Alpha -Changelog "Fix the ensemble start"
```

`release.ps1` picks the next version (one above the published one and the channel's tags), tags HEAD and
pushes the tag. The plugin's `release.yml` calls [plugin-release.yml](.github/workflows/plugin-release.yml), which:

1. builds the plugin with `-p:Version=<tag version>` against the latest Dalamud;
2. creates the GitHub release with `<InternalName>-<version>.zip`;
3. updates the plugin's entry in `pluginmaster.json` here (version, links, LastUpdate, changelog) and pushes it.

A tag can be rebuilt from the plugin's Actions tab: Release → Run workflow → tag.

### From this machine (fallback)

```powershell
./release.ps1 -Local            # add -DryRun to only build and show what would be published
```

Builds locally, creates the release with the zip through the GitHub API, and commits and pushes
`pluginmaster.json` from the sibling `DalamudPlugins` checkout. Needs `GITHUB_TOKEN` (contents write on the
plugin repository) or a logged-in `gh`. The workflow that the new tag starts sees the finished release and skips.

### Changelog

`-Changelog` becomes the annotated tag message, the release notes and the installer changelog. Without it the
pluginmaster changelog stays as it was. The release notes end with a compare link to the previous tag of the same
channel (Alpha compares with Alpha, Beta with Beta).

### Setup for a plugin repository

1. `release.json` at the repository root (format in [Resolve-ReleaseTag.ps1](scripts/Resolve-ReleaseTag.ps1)).
2. `.github/workflows/release.yml` calling `zunetrix/DalamudPlugins/.github/workflows/plugin-release.yml@main`
   with `secrets: inherit`.
3. `release.ps1` forwarding to [Release-Plugin.ps1](scripts/Release-Plugin.ps1); `!/release.ps1` in `.gitignore`
   when `*.ps1` is ignored.
4. Write access to this repository for the workflow, as an organization secret shared with the plugin
   repositories (or a repository secret), one of:
   - `PLUGINS_REPO_DEPLOY_KEY`: private half of an SSH key whose public half is a deploy key of this
     repository with write access (Settings → Deploy keys). Does not expire.
   - `PLUGINS_REPO_TOKEN`: fine-grained token owned by the organization with Contents read and write on this
     repository (the organization must allow fine-grained tokens).
