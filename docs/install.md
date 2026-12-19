# Installing the launcher

This page covers what the README's [Get it](../README.md#get-it) leaves out:

- [Install from a release](#install-from-a-release): what `install.ps1` checks, its options,
  when it refuses, the one-line install, and what differs [on Linux](#on-linux).
- [Install from a git clone](#install-from-a-git-clone), for contributors.
- [Where to run it](#where-to-run-it), and where not.
- [Releases](#releases): what a release holds, and how to check one.

## Install from a release

The steps are in the README's [Get it](../README.md#get-it). At step 2, the GitHub CLI also
checks that the file belongs to that published release. Put the release's version in place of
`vX.Y.Z`:

```powershell
gh release verify-asset vX.Y.Z install.ps1 --repo Ochsyp/local-ai-launcher
```

### What install.ps1 does

```mermaid
flowchart TD
  A["Ask GitHub for the<br>latest release"] --> R{"A draft, prerelease<br>or not immutable?"}
  R -->|yes| X
  R -->|no| B["Download its zip"]
  B --> C{"Zip's SHA-256 and every<br>file match?"}
  C -->|no| X["Refuse; nothing changes"]
  C -->|yes| D["Put the release into<br>versions\vX.Y.Z"]
  D --> E["That version writes local-ai.cmd<br>and current"]
```

1. `install.ps1` asks GitHub for the latest release and downloads its zip.
2. It checks the zip and every file in it as `update` does; [The launcher](updates.md#the-launcher)
   lists the checks.
3. It puts the release into `versions\vX.Y.Z`.
4. That version's own module then writes `local-ai.cmd` and the file `current`, which names the
   active version.

Its options:

| Option | What it does |
|---|---|
| `-Tag vX.Y.Z` | installs that release instead of the latest one |
| `-AddToPath` | adds the launcher's folder to your user Path, so that `local-ai` works in the windows you open from then on |
| `-Shortcuts` | runs `local-ai shortcuts`, which makes Start menu shortcuts, on Linux menu entries; see [Start menu shortcuts](reference.md#start-menu-shortcuts) |

It refuses, and then changes nothing:

- a draft, a prerelease, or a release that is not immutable. `install.ps1` reads no settings, so
  `Launcher.RequireImmutable` does not apply to it;
- any failed check;
- while another version is installed and whole, because `local-ai update` moves between
  versions. Step 3 of [Get it](../README.md#get-it) says what to run instead.

To set up the active version anew, for example after `local-ai.cmd` was deleted, run it again
with `-Tag` and that version.

### The one-line install

`install.ps1` also runs straight from the release, in one line.

**Warning:** the one-liner runs the script as soon as it arrives, before you or anything else can
check it. It trusts GitHub and the HTTPS connection alone. The steps of
[Get it](../README.md#get-it) check the file first.

The line:

```powershell
irm https://github.com/Ochsyp/local-ai-launcher/releases/download/v1.3.0/install.ps1 | iex
```

To pass options, make a script block of it:

```powershell
& ([scriptblock]::Create((irm https://github.com/Ochsyp/local-ai-launcher/releases/download/v1.3.0/install.ps1))) -AddToPath -Shortcuts
```

The address names one release, so it always gets the same `install.ps1`. The script still
installs the latest release unless you pass `-Tag`.

### On Linux

On Linux, `install.ps1` runs in PowerShell 7.5 or later, with `-Tag`, `-AddToPath` and
`-Shortcuts`. It refuses an older PowerShell and any release before 1.3.0. The README's
[On Linux](../README.md#on-linux) has the steps.

- It checks and stages the release as on Windows, in `~/.local/share/local-ai-launcher`, or
  in `local-ai-launcher` below `XDG_DATA_HOME` when that is a full path.
- That version writes the shim `local-ai` and the file `current` there. The shim runs only the
  version that `current` names, which must be a tag `vX.Y.Z`, from its own folder.
- `-AddToPath` links `~/.local/bin/local-ai` to the shim. Most distributions put that folder on
  `PATH`, and `install.ps1` warns when the `PATH` of its window lacks it.
- A `local-ai` that is in `~/.local/bin` already, such as a link to a git clone, stays.
  `-AddToPath` then fails, saying that the launcher is installed but not linked.

The one-line install works in `pwsh` as well, with the address of release 1.3.0 or newer: the
`install.ps1` of an older release does not install on Linux.

## Install from a git clone

For contributors.

1. Clone the repository. If you downloaded it as a ZIP file, unblock the files first, since
   Windows refuses to run downloaded scripts. Put your folder in place of the path:

   ```powershell
   Get-ChildItem -LiteralPath 'C:\path\to\local-ai-launcher' -Recurse -File | Unblock-File
   ```

2. Open a console window or Windows Terminal in the repository folder, and run
   `.\local-ai.cmd install` there. To update the launcher's code, run `git pull` on `main`.

On Linux, run `./local-ai install` in the clone instead, and update it there with `git pull` on
`main` as well.

## Where to run it

Run `local-ai.cmd` from a console window, Windows Terminal or the Start menu shortcuts.

**Packaged apps.** Do not run it from a terminal built into a packaged app, one that Windows runs
in the app's own container. Windows puts the folders that such an app's processes create in
`%LOCALAPPDATA%` and `%APPDATA%` into the package's private store. Other windows never see them
there. The launcher detects this:

- every verb but `status` then refuses to run, with exit code 1, and changes nothing;
- `status` reports it;
- `install.ps1` refuses as well.

A private copy of `%LOCALAPPDATA%\local-ai` below `%LOCALAPPDATA%\Packages` also blocks every
verb but `status`. Check whether the copy holds logs or state that the real folder lacks, then
move it out of `%LOCALAPPDATA%\Packages`.

## Releases

A release on the [Releases page](https://github.com/Ochsyp/local-ai-launcher/releases) holds three
files:

| File | What it is |
|---|---|
| `local-ai-launcher-X.Y.Z.zip` | the folder `local-ai-launcher-X.Y.Z`, described below |
| `install.ps1` | the zip's `src\install.ps1`, which installs a release; see [Install from a release](#install-from-a-release) |
| `SHA256SUMS` | the SHA-256 of the zip and of `install.ps1` |

The zip's folder holds `local-ai.cmd`, `local-ai`, `src`, `config`, `docs`, `VERSION`, the
README, the CHANGELOG, LICENSE and SECURITY.md. `docs` leaves out `docs\writing.md` and
`docs\release-contract.md`, which are for contributors. It also holds the manifest
`local-ai-release.json`, which lists the SHA-256 of every other file. The tests, CI and the
other development files stay in the repository.

How they are built:

- `.github/workflows/release.yml` builds each release on GitHub's hosted runners from a commit
  on `main`, and only as a draft. The maintainer reviews and publishes it; publishing creates the
  tag `vX.Y.Z` on that commit. A published release is immutable: its files and its tag cannot
  change.
- Each job gets only the permissions it needs. The job that writes the draft checks out only the
  standard's `.github/standard/bin` of that commit and runs its `release-draft`, never the
  launcher's own code or the build.
- The build signs a build provenance attestation for each of the three files, through Sigstore's
  public-good instance, recorded in its public transparency log.
- GitHub records a release attestation for each published release.
- `SHA256SUMS` and the manifest in the zip come with the release itself, so they show a damaged
  download but are no signature; the attestations show where the files came from.

To check a download, compare its SHA-256 with the line in `SHA256SUMS`. Put the release's
version in place of `X.Y.Z`; this prints `True` when they match:

```powershell
$zip = 'local-ai-launcher-X.Y.Z.zip'
(Get-Content .\SHA256SUMS) -contains ((Get-FileHash -Algorithm SHA256 ".\$zip").Hash.ToLowerInvariant() + "  $zip")
```

On Linux, `sha256sum --check --ignore-missing SHA256SUMS` checks each download in the folder.

The GitHub CLI also checks where the zip came from, and that the release is the one GitHub
attested. Run each of these, with the version in place of `X.Y.Z`; each must end without an
error:

- `gh attestation verify local-ai-launcher-X.Y.Z.zip --repo Ochsyp/local-ai-launcher --signer-workflow Ochsyp/local-ai-launcher/.github/workflows/release.yml --source-ref refs/heads/main --deny-self-hosted-runners`
- `gh release verify vX.Y.Z --repo Ochsyp/local-ai-launcher`
- `gh release verify-asset vX.Y.Z local-ai-launcher-X.Y.Z.zip --repo Ochsyp/local-ai-launcher`

[CONTRIBUTING.md](https://github.com/Ochsyp/local-ai-launcher/blob/main/CONTRIBUTING.md)
describes how a release is made, and
[the release contract](https://github.com/Ochsyp/local-ai-launcher/blob/main/docs/release-contract.md)
what each one holds. The zip leaves both out.
