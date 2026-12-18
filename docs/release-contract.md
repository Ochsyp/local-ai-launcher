# Release contract

These are the rules that whatever installs or updates the launcher from a release relies on.
They cover the version, the release assets, the install folder, `state.json` and the handover
between versions. The page is for contributors, so the release zip leaves it out.

- A change to one of these rules is a MAJOR change.
- An added asset is a MINOR change, since `update` and `install.ps1` look only for the assets
  they know.
- The list of paths the zip leaves out describes the zip of today. It is no rule: an installer
  relies on the manifest, which names every file. So a change to that list is no MAJOR change by
  itself. These stay rules: the manifest; the names of the tag, the assets, the zip's folder and
  the manifest; and the files the launcher needs to run, which `Assert-ReleaseZip` checks.

## Version and tag

- `VERSION` at the repository root holds one line `X.Y.Z` and a line feed. It is the only
  launcher version.
- `VERSION` in `src\image_gate.py` is the image gate's own protocol version.
- Without `VERSION`, `status -Json` reports `launcher.version` as null.
- The tag and the release title are `vX.Y.Z`.
- The release notes are the CHANGELOG section from `## [X.Y.Z] - YYYY-MM-DD` up to the next
  `## [` heading, without the link reference lines.

## The zip

The asset `local-ai-launcher-X.Y.Z.zip` is
`git archive --format=zip --prefix=local-ai-launcher-X.Y.Z/` of the built commit, made with
`TZ=UTC`.

- Today the export-ignore lines in `.gitattributes` keep these out: `.github`, `.githooks`, `ci`,
  `tests`, `.editorconfig`, `.gitattributes`, `.gitignore`, `.gitleaksignore`, `.shellcheckrc`,
  `PSScriptAnalyzerSettings.psd1`, `CONTRIBUTING.md`, `docs/writing.md` and this file.
- The eol attributes apply: `*.cmd`, `*.ps1`, `*.psm1` and `*.psd1` have CRLF line ends, every
  other file LF.
- The same commit gives the same zip bytes with the same git version. `tests\Release.Tests.ps1`
  checks that.
- So does the dry run on pull requests, which builds the release twice and compares the builds.

### The manifest

A second `git archive` pass adds `local-ai-launcher-X.Y.Z/local-ai-release.json` with
`--add-file`. That gives it the commit time, as every other entry has.

- It lists every other file of the folder by its path there, with forward slashes, in ordinal
  order.
- For each file it gives the SHA-256 of its bytes in lowercase hex.
- It is ASCII with LF line ends, indented by two spaces:

```text
{
  "schema": 1,
  "name": "local-ai-launcher",
  "version": "X.Y.Z",
  "tag": "vX.Y.Z",
  "commit": "<the commit's 40 hex digits>",
  "files": {
    "CHANGELOG.md": "<SHA-256 in lowercase hex>",
    ...
  }
}
```

### Limits

Every installed version and every `install.ps1` refuse a release zip that:

- is above 64 MB;
- holds more than 10000 entries, or more than 256 MB once extracted;
- holds an entry with more bytes than the zip states for it. They refuse it before more than
  that is written.

They also refuse:

- two entries whose names differ only in case;
- a file where another entry needs a folder;
- a path segment that is a device name such as `AUX` or `NUL`;
- a path segment that ends in a dot or a space;
- a path segment that holds `"`, `*`, `:`, `<`, `>`, `?`, `|` or a control character.

A release stays within these limits, which `Assert-ReleaseZip` checks in the build.

## The other assets

- **`install.ps1`** is the zip's `local-ai-launcher-X.Y.Z/src/install.ps1`, byte for byte, with
  CRLF line ends. The `verify` job compares the two.
  - It runs as a file and through `irm <address> | iex`. So it never calls `exit` and never
    reads its own path.
  - It holds a copy of the lines from `# BEGIN LAUNCHER RELEASE FUNCTIONS` to
    `# END LAUNCHER RELEASE FUNCTIONS` of `src\LocalAI.psm1`.
  - `tests\LocalAI.Launcher.Tests.ps1` compares that copy, so `install.ps1` checks and stages a
    release as `update` does.
- **`SHA256SUMS`** holds one line per other asset, in ASCII: the SHA-256 in lowercase hex, two
  spaces and the file name, then a line feed.
- **Attestations.** A build provenance attestation covers each asset: the zip, `install.ps1`
  and `SHA256SUMS`. `release.yml` of this repository signs them on `refs/heads/main`.

## The install folder

A release install lives in `%LOCALAPPDATA%\Programs\local-ai-launcher`. It holds:

| Item | What it is |
| --- | --- |
| `local-ai.cmd` | The shim. Nothing rewrites it once it exists, and it runs only from that folder. |
| `current` | A file that holds the active tag `vX.Y.Z` and CRLF. |
| `versions\vX.Y.Z` | One folder per release, which never changes once it is in place. |

Every release keeps these, which older installs call:

- **`local-ai.cmd` at the top of its folder.** The shim of every release install runs
  `versions\vX.Y.Z\local-ai.cmd` with all of its arguments.
- **`local-ai` at the top of its folder**, from 1.3.0 on. The shim of a release install on
  Linux runs `versions/vX.Y.Z/local-ai` with `sh` and all of its arguments.
- **`Install-LocalAILauncher -Root <install folder> -Tag vX.Y.Z`**, exported by
  `src\LocalAI.psm1`. Every older `install.ps1` imports it from the release it installs and calls
  it. It:
  - checks that version's folder against its manifest;
  - writes the shim when it is missing;
  - points `current` at that version.
- **The verb `shortcuts`.** `install.ps1 -Shortcuts` runs it through the shim on the release it
  has just installed. It ends with 0 when done, 2 with warnings and any other code on a failure.
- **The verb `install`**, which `install.ps1` names as the next step.

### On Linux

From 1.3.0 on, a release install on Linux lives in `~/.local/share/local-ai-launcher`, or in
`local-ai-launcher` below `XDG_DATA_HOME` when that is a full path. It holds:

| Item | What it is |
| --- | --- |
| `local-ai` | The shim, a `sh` script that anyone may run. Nothing rewrites it once it exists. |
| `current` | A file that holds the active tag `vX.Y.Z` and LF; the shim also takes CRLF. |
| `versions/vX.Y.Z` | One folder per release, which never changes once it is in place. |

- The shim finds its own folder through a link too. `install.ps1 -AddToPath` links
  `~/.local/bin/local-ai` to it, and `uninstall` removes only a link that leads there.
- `Install-LocalAILauncher` writes this shim in place of `local-ai.cmd`.
- The verb `shortcuts` writes the menu entries `local-ai-<verb>.desktop`. Each names the
  `local-ai` it runs in the key `X-LocalAI-Target`, which `update` of a later version reads to
  find the entries of this install.
- `state.json` lies in `~/.local/share/local-ai`, which follows `XDG_DATA_HOME` too.

## state.json

`state.json` in `%LOCALAPPDATA%\local-ai` holds
`Launcher = @{ Version; Previous; LastCheck = @{ CheckedAt; Latest; Digest; Error } }`.

- `Version`, `Previous` and `Latest` are tags `vX.Y.Z`.
- `CheckedAt` is a number of UTC ticks.
- `Digest` is `sha256:<hex>`, and `Error` is the error text.

One version writes it and another reads it across the handover and `update -Rollback`. So later
versions keep these keys and their types.

## The handover

`update` hands over to the version it staged by running that version's `src\local-ai.ps1` as
`update [-Tools] -ActivateLauncher vX.Y.Z`. `update -Rollback` hands over to the version before
in the same way. On Windows that runs in Windows PowerShell, on Linux in the `pwsh` that runs
the launcher.

Every later version must accept that call. It:

1. checks its settings;
2. shows the plan, with the line `Launcher: vOLD -> vNEW` when `current` names another version;
3. asks once;
4. on yes, when parts change, first stops what runs;
5. then points `current` at vX.Y.Z, before it changes any part.

`-ActivateLauncher` is hidden from help and is not for people.
