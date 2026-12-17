# Contributing

local-ai-launcher has one maintainer. This file says how a change reaches `main`, how to check
it, and how a release is made.

<!-- standard:begin workflow -->
## Workflow

Every change reaches `main` through a pull request that the maintainer reviews and merges. This
holds for the maintainer too.

1. Branch from an up-to-date `main`: `phase/<n>-<slug>` for a phase of the plan, or `fix/`,
   `feat/`, `docs/` or `chore/` plus a short slug.
2. Write commit messages and the pull request title as Conventional Commits (`feat:`, `fix:`,
   `docs:`, `chore:`, `ci:`, `test:`, `refactor:`).
3. Add a line under `## [Unreleased]` in `CHANGELOG.md`. Three kinds of pull request add none
   there:

   | Pull request | Where its change is listed |
   |---|---|
   | a release, `chore/release-X.Y.Z` | it moves the lines into the new version |
   | the fix of a draft release, `fix/release-X.Y.Z-<slug>` | its line goes into that version's section |
   | a Dependabot update | the next release pull request sums it up |

4. Run the checks in Checks below, and fix what they find.
5. Push the branch and open a pull request against `main`. Before every `gh pr create` and
   `gh pr edit`, run `.github/standard/bin/pr-text` on the title and the body. It refuses
   denylist terms and rule pack hits, and never prints them.
6. Start the next phase only after the pull request is merged.

One pull request holds one change.

The maintainer works on this repository only on a machine with the maintainer's git
configuration, never in a hosted environment such as a codespace or a cloud workspace. Guard rails
below says what that configuration does, and what any other clone of this repository needs, such
as one made from a local path.

An outside contributor's pull request is reviewed in the browser and through CI. Hooks run from
the checked-out tree with the maintainer's credentials, even during a fetch, so:

- never check out a fork's pull request branch in a clone with the hooks on;
- clone a fork only with `git clone <fork URL>` or `gh repo clone <fork> <folder> --no-upstream`,
  into a scratch folder, and never add a remote for this repository there.
<!-- standard:end workflow -->

<!-- standard:begin guard-rails -->
## Guard rails

GitHub's ruleset on `main` blocks direct pushes, force pushes and its deletion, and the merge
of a pull request whose `all-passed` or `scan` check failed.

The hooks in `.githooks/` guard every commit and push. They refuse:

- **`pre-commit`**, and `pre-merge-commit` for a merge:
  - a commit while `main` or `master` is checked out;
  - a changed copy of the standard, or a staged file above `MAX_BLOB_KB`;
  - staged content, path names, author or committer that hold a denylist term or a rule pack hit.
- **`commit-msg`:** such a term or hit in the message.
- **`pre-push`:**
  - a push to `main` or `master`;
  - every tag push except a `v*` tag under `RELEASE_KIND=legacy`;
  - a branch or tag name with a term or hit;
  - a term or hit in what the pushed commits bring in, which covers rebase, cherry-pick and `am`
    too;
  - a line that the branch adds to `CHANGELOG.md` in a form CI would refuse. A branch without its
    line still goes through, and CI asks for it;
  - under `DOC_CHECK=fail`, a `doc-check` finding that the pushed branch brings;
  - what this repository's own `ci/pre-push` refuses, where there is one.

Two sources say what is private:

- **The denylists** hold names that must never be committed. They never leave the maintainer's
  machine.
- **The rule packs** in `.githooks/rules/` hold patterns: private addresses, local host names,
  MAC addresses, home paths and e-mail addresses. Disk and VM identifiers count where the config
  turns on their packs.

A refusal names the file, the line and the kind of finding, never the value.

The maintainer's git configuration turns the hooks on and loads the denylists for every clone of
this repository's GitHub URL. In any other clone of this repository, such as one made from a
local path, the hooks are off. Turn them on once, right after cloning:

```sh
git config core.hooksPath .githooks
```

Without the maintainer's configuration they may find no denylist; then they say so and run only
the rule packs. Never use `--no-verify`.
<!-- standard:end guard-rails -->

<!-- standard:begin standard -->
## The repository standard

Some files here are copies from repo-standard, the standard that these repositories share:

- the files that `.github/standard/MANIFEST` lists;
- each block between `standard:begin` and `standard:end` markers, such as this one.

Never edit them here. A change to them takes this way:

```mermaid
flowchart LR
  A["Change merged<br>in repo-standard"] --> B["Release vX.Y.Z<br>published"]
  B --> C["Sync: a pull request<br>from chore/standard-X.Y.Z"]
  C --> D["CI checks the copies<br>against the MANIFEST"]
  D --> E["Maintainer reviews<br>and merges"]
```

1. The change is merged in repo-standard, which publishes it in a release `vX.Y.Z`.
2. The maintainer makes a branch `chore/standard-X.Y.Z` from an up-to-date `main`. A sync writes
   that release's copies and blocks into it, for one pull request.
3. CI fails when a copy or block differs from the MANIFEST, or changes on a branch other than
   `chore/standard-*`.
4. The maintainer reviews and merges the pull request.

Some changes need a branch of their own kind:

| A pull request that | comes from |
|---|---|
| switches `VISIBILITY` or `SEAL`, or moves off `RELEASE_KIND=legacy` | a `chore/standard-*` branch, since it changes blocks or copies |
| loosens a check by rule 10 in `.github/standard/README.md`, such as a switch to `RELEASE_KIND=legacy` | a `chore/privacy-*` branch, in a pull request of its own |

When a private repository goes public, it does so in this order:

1. A pull request sets `VISIBILITY=public`, and a sync writes the public block texts into it.
2. The maintainer switches the repository to public on GitHub, and turns on the security settings
   and the ruleset that those texts promise.
3. A new commit on that branch reruns its checks. A rerun from the Actions page keeps the old
   private flag.
4. That pull request merges before anything else. Until it does, `main` says private while GitHub
   says public, and both CI on `main` and the maintainer's audit fail.
<!-- standard:end standard -->

## Checks

Run these from the repository root.

- In Windows PowerShell 5.1, with PSScriptAnalyzer 1.25.0 and Pester 6.2.0 installed: the
  analyzer over `src`, `config`, `tests`, `ci` and `.github`, then every Pester test. The
  script points `LOCALAPPDATA` at a temporary folder, so the tests leave a real install alone.

  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-checks.ps1
  ```

- The image gate tests, with a Python 3.12 or newer that has the packages in
  `tests\requirements.txt`:

  ```text
  <python> -I -B -m unittest discover -s tests -p "test_*.py"
  ```

- In Git Bash: the copies of the standard and the hooks on this clone, then the privacy rules
  over the tree. Both print counts and paths, never a value.

  ```sh
  sh .github/standard/bin/standard-check --local
  sh .githooks/privacy-scan --tracked
  ```

- When a change touches the standard's files: its bats suites, one file at a time in Git Bash,
  for example `bats .github/standard/tests/hooks.bats`. `.github/standard/bin/install-tools bats`
  installs the pinned bats and prints its folder.

CI adds the rest:

- The `ci` workflow runs the stages `lint` and `test` (`ci/lint.ps1` and `ci/test.ps1` on
  Windows), `hooks-windows`, the gate `all-passed`, and the job `standard`. That job checks:
  - the standard's copies, the config, actionlint and the standard's suites;
  - the privacy rules over the tree, and the documents against `docs/writing.md`;
  - `VERSION` against `CHANGELOG.md`, and the pull request's title and changelog entry.
- The `secret-scan` workflow runs the job `scan`.
- `release.yml` runs its dry run (see [Release contract](#release-contract)) for a pull request that
  changes `VERSION`, `.gitattributes`, `.github/standard.conf`, the release workflows or tools, or
  `ci/release-build.ps1`. A change to `.github/scripts/` alone gets no dry run;
  `tests/Release.Tests.ps1` checks it. Nor does a change to `src/` or `config/`, although both ship
  in the zip; the release run on `main` builds them before anything is drafted.

CI fails on any skipped bats test. A Pester test skips only where the runner lacks what it needs,
such as 8.3 short names. The Pester summary line shows how many skipped.

The module's Pester tests are split by area into `tests\LocalAI.<Area>.Tests.ps1`, which share
`tests\LocalAI.TestSetup.ps1`. A new test checks the key words of a message, not its whole
sentence, unless the line is one that people or scripts rely on, such as `update`'s
`Launcher: <from> -> <to>`.

On a CI runner, `ci/test.ps1` ends with `ci/files-server-live.ps1`. That script installs the
pinned mcpo and files server, and fails unless each of these holds:

- They offer exactly `Files.AllowedTools` and one folder.
- After it changes `Files.Root`, `start`'s own code restarts mcpo, which must then serve only the
  new folder.
- When it starts mcpo with no hidden tools, the server's `--read-only` alone leaves exactly the
  ten read tools that `Get-LiveReadOnlyTool` in that script lists.

A server upgrade that adds a read tool updates that list too. The script's last line says whether
to re-run the job (a failed install step) or look at the change (a real difference).

## Test data

The tests use made-up values only: the Windows homes of users `User` and `Test`, addresses from
`192.0.2.0/24` and the link-local test address of `Test-LocalHostName`, and placeholder names
and tokens. The privacy rules run with the pack `base`.

`.github/standard.conf` exempts these made-up values. It also exempts two findings of the rules
that are not private data: the folder suffixes `.local-ai-clone`, `.local-ai-old-venv` and
`.local-ai-removing`, and GitHub's support address in the sign-off of Dependabot's commits. A
comment above each exemption says what it covers.

<!-- standard:begin releasing -->
## Releasing

GitHub Actions builds each release, and only the maintainer publishes it, in the browser.

```mermaid
flowchart TD
  A["Pull request chore/release-X.Y.Z<br>with release-prepare's changes"] --> B["Maintainer reviews<br>and squash-merges it"]
  B --> C["release workflow: checks, build,<br>draft release vX.Y.Z"]
  C --> D{"Is the draft right?"}
  D -->|no| E["Fix pull request<br>fix/release-X.Y.Z-slug, rerun"]
  E --> C
  D -->|yes| F["Maintainer publishes it;<br>GitHub creates the tag"]
  F --> G["verify job checks<br>the published release"]
```

1. On a branch `chore/release-X.Y.Z` from an up-to-date `main`, run
   `.github/standard/bin/release-prepare X.Y.Z`. It writes `VERSION`, the `VERSION_COPY` files
   and the `CHANGELOG.md` section with its links. It prints the pull request's body, which names
   the dependency updates since the last release. Commit, push and open the pull request with
   that body. CI checks the version, the date and the links.

   For a zip, tar or stack release, the dry run of the `release` workflow builds it twice and
   compares the builds. It runs on every pull request that touches the release files:
   `VERSION`, `.gitattributes`, the config, the `release` and `image` workflows,
   `.github/standard/bin/release-*`, the `lib.bash` and `conf` they use, or `ci/release-*`.
2. The maintainer reviews and squash-merges it. The push to `main` that changes `VERSION` runs
   the `release` workflow on that commit:
   - the checks of `ci`;
   - the build;
   - an attestation, in a public repository;
   - a draft release `vX.Y.Z` of that commit.
3. The maintainer checks the draft: notes, assets, target commit, image digest. For a zip, tar or
   stack release, `gh release download` puts the draft's assets into a folder `DIR`. Then
   `.github/standard/bin/release-build --compare DIR`, run at the target commit, compares them
   with a local build, file by file. Then the maintainer clicks **Publish release**, and GitHub
   creates the tag and the immutable release. The `verify` job then checks the published release,
   and the maintainer looks for it to pass.
4. To fix a draft, merge a pull request from `fix/release-X.Y.Z-<slug>`; its `CHANGELOG.md` line
   goes into `## [X.Y.Z]`. Then run the `release` workflow on `main` (Actions, release, Run
   workflow). Merge nothing else until the draft is published: CI says so on every pull request
   while a release waits.
5. Never delete a published release. Tick **Set as a pre-release** on a bad one instead, so that
   clients and updaters ignore it, and ship X.Y.Z+1. For a container image, the tick also moves
   `latest` back.

No one creates a release tag by hand, and no script or automation publishes a release, or edits
or deletes a published one.
<!-- standard:end releasing -->

In this repository, each release pull request also points the README's *Install from a release*
at the new release. The `install.ps1` one-liner and its script block form name
`releases/download/vX.Y.Z/install.ps1`. `release-prepare` leaves these two lines to whoever
prepares the release.

The build runs `ci/release-build.ps1` on Windows. It builds the zip, `install.ps1` and
`SHA256SUMS` with `.github/scripts/LocalAIRelease.psm1`.

Leave v1.0.0 and v1.0.1 as they are. The `verify` job also runs when a release is edited, and
those two releases attest only their zip, so marking one as a pre-release would fail that run.

## Release contract

Whatever installs or updates the launcher from a release relies on these rules, so a change to
one of them is a MAJOR change. An added asset is a MINOR change, since `update` and
`install.ps1` look only for the assets they know.

- `VERSION` at the repository root holds one line `X.Y.Z` and a line feed. It is the only
  launcher version; `VERSION` in `src\image_gate.py` is the image gate's own protocol version.
  Without `VERSION`, `status -Json` reports `launcher.version` as null.
- The tag and the release title are `vX.Y.Z`. The release notes are the CHANGELOG section from
  `## [X.Y.Z] - YYYY-MM-DD` up to the next `## [` heading, without the link reference lines.
- The asset `local-ai-launcher-X.Y.Z.zip` is
  `git archive --format=zip --prefix=local-ai-launcher-X.Y.Z/` of the built commit, made with
  `TZ=UTC`. The export-ignore lines in `.gitattributes` keep out `.github`, `.githooks`, `ci`,
  `tests`, `.editorconfig`, `.gitattributes`, `.gitignore`, `.gitleaksignore`, `.shellcheckrc`,
  `PSScriptAnalyzerSettings.psd1`, `docs/writing.md` and this file. The eol attributes apply:
  `*.cmd`, `*.ps1`, `*.psm1` and `*.psd1` have CRLF line ends, every other file LF.
- A second `git archive` pass adds `local-ai-launcher-X.Y.Z/local-ai-release.json` with
  `--add-file`, which gives it the commit time as every other entry has. This manifest lists
  every other file of the folder by its path there, with forward slashes, in ordinal order, and
  the SHA-256 of its bytes in lowercase hex. It is ASCII with LF line ends, indented by two
  spaces:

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

- The asset `install.ps1` is the zip's `local-ai-launcher-X.Y.Z/src/install.ps1`, byte for byte,
  with CRLF line ends; the `verify` job compares the two. It runs as a file and through
  `irm <address> | iex`, so it never calls `exit` and never reads its own path. It holds a copy of
  the lines from `# BEGIN LAUNCHER RELEASE FUNCTIONS` to `# END LAUNCHER RELEASE FUNCTIONS` of
  `src\LocalAI.psm1`, which `tests\LocalAI.Launcher.Tests.ps1` compares, so it checks and stages a
  release as `update` does.
- The asset `SHA256SUMS` holds one line per other asset: the SHA-256 in lowercase hex, two
  spaces and the file name, then a line feed, in ASCII.
- A build provenance attestation covers each asset: the zip, `install.ps1` and `SHA256SUMS`.
  `release.yml` of this repository signs them on `refs/heads/main`.
- A release install lives in `%LOCALAPPDATA%\Programs\local-ai-launcher`: the shim
  `local-ai.cmd`, which nothing rewrites once it exists and which runs only from that folder,
  the file `current`, which holds the active tag `vX.Y.Z` and CRLF, and one folder
  `versions\vX.Y.Z` per release, which never changes once it is in place.
- Every release keeps `local-ai.cmd` at the top of its folder, as the shim of every release
  install runs `versions\vX.Y.Z\local-ai.cmd` with all of its arguments. Every release's
  `src\LocalAI.psm1` exports `Install-LocalAILauncher -Root <install folder> -Tag vX.Y.Z`, which
  checks that version's folder against its manifest, writes the shim when it is missing and
  points `current` at that version: every older `install.ps1` imports it from the release it
  installs and calls it.
- Every release keeps the verb `shortcuts`, which `install.ps1 -Shortcuts` runs through the shim
  on the release it has just installed, and which ends with 0 when done, 2 with warnings and any
  other code on a failure. It also keeps the verb `install`, which `install.ps1` names as the
  next step.
- Every installed version and every `install.ps1` refuse a release whose zip is above 64 MB, holds
  more than 10000 entries or more than 256 MB once extracted, or holds an entry with more bytes than
  the zip states for it, which they refuse before more than that is written. They also refuse two
  entries whose names differ only in case, a file where another entry needs a folder, and a path
  segment that is a device name such as `AUX` or `NUL`, that ends in a dot or a space, or that holds
  `"`, `*`, `:`, `<`, `>`, `?`, `|` or a control character. A release stays within these limits,
  which `Assert-ReleaseZip` checks in the build.
- `state.json` in `%LOCALAPPDATA%\local-ai` holds
  `Launcher = @{ Version; Previous; LastCheck = @{ CheckedAt; Latest; Digest; Error } }`: the
  tags `vX.Y.Z`, `CheckedAt` as a number of UTC ticks, the digest `sha256:<hex>` and the error
  text. One version writes it and another reads it across the handover and `update -Rollback`,
  so later versions keep these keys and their types.
- `update` hands over to the version it staged by running that version's `src\local-ai.ps1` as
  `update [-Tools] -ActivateLauncher vX.Y.Z`, and `update -Rollback` hands over to the version
  before in the same way. Every later version must accept that call: it checks its settings,
  shows the plan with the line `Launcher: vOLD -> vNEW` when `current` names another version,
  asks once, and on yes points `current` at vX.Y.Z before it changes any part; when parts
  change, it first stops what runs. `-ActivateLauncher` is hidden from help and is not for
  people.
- The same commit gives the same zip bytes with the same git version. `tests\Release.Tests.ps1`
  checks that, and so does the dry run on pull requests, which builds the release twice and
  compares the builds.
