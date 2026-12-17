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
- `release.yml` runs its dry run, which builds the release twice, for a pull request
  that changes one of these:
  - `VERSION`, `.gitattributes` or `.github/standard.conf`;
  - the release workflows, the standard's release tools, or the `lib.bash` and `conf` they use;
  - `ci/release-build.ps1`.

  A change to `.github/scripts/` alone gets no dry run; `tests/Release.Tests.ps1` checks it. Nor
  does a change to `src/`, `config/` or `docs/`, although they ship in the zip; the release
  run on `main` builds them before anything is drafted.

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

## Repository layout

```text
local-ai.cmd                        entry point; runs src\local-ai.ps1 with Windows PowerShell 5.1
src\local-ai.ps1                    parses the verb and switches, then calls Invoke-LocalAI
src\LocalAI.psm1                    the launcher: settings, install, start, stop, status, update, uninstall, shortcuts
src\install.ps1                     installs a release; holds a copy of the module's release functions
src\image_gate.py                   the image gate in front of ComfyUI
config\defaults.psd1                every default setting and version pin
config\local-chat.Modelfile         builds the local-chat alias in Ollama
config\comfyui\                     the image workflow, its node mapping for Open WebUI, and the torch pins
config\files-server\                package.json and lockfile of the files server
tests\LocalAI.<Area>.Tests.ps1      Pester tests for the module and install.ps1, one file per area
tests\LocalAI.TestSetup.ps1         the setup and helpers those tests share
tests\Config.Tests.ps1              Pester checks on the tracked configuration
tests\Release.Tests.ps1             Pester tests for the release scripts and the export-ignore rules
tests\FilesServerLive.Tests.ps1     Pester tests for the live check of the files server
tests\RunChecks.Tests.ps1           Pester test that run-checks.ps1 fails when Pester runs no test
tests\test_image_gate.py            unittest tests for the image gate
tests\run-checks.ps1                runs PSScriptAnalyzer and the Pester tests
tests\requirements.txt              Python packages the image gate tests need, pinned with hashes
tests\requirements-live.txt         the uv that only the live check uses, pinned with hashes
ci\lint.ps1, ci\test.ps1            the CI stages lint and test: run-checks.ps1 and the image gate tests
ci\files-server-live.ps1            the live check of the files server
ci\release-build.ps1                the release build that the standard's release.yml runs
PSScriptAnalyzerSettings.psd1       PSScriptAnalyzer rules
docs\*.md                           the user's pages, shipped in the release zip, but for the two below
docs\release-contract.md            the release contract, for contributors; not in the zip
docs\writing.md                     the standard's writing rules for doc-check; not in the zip
.githooks\                          the standard's hooks: no commit or push to main, no private data
.github\standard.conf               this repository's settings for the repository standard
.github\standard\                   the standard's tools and tests; MANIFEST lists every copy
.github\                            Dependabot and the pull request template
.github\workflows\                  the standard's workflows: ci, release, image and secret-scan
.github\scripts\                    the zip build behind ci\release-build.ps1
.editorconfig, .gitattributes       editor settings and line endings
.shellcheckrc                       ShellCheck settings for the standard's shell scripts
.gitignore                          keeps secrets, weights and logs out of git
VERSION                             the launcher's version, X.Y.Z
```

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

In this repository, each release pull request also points *The one-line install* in
`docs/install.md` at the new release. The `install.ps1` one-liner and its script block form name
`releases/download/vX.Y.Z/install.ps1`. `release-prepare` leaves these two lines to whoever
prepares the release.

The build runs `ci/release-build.ps1` on Windows. It builds the zip, `install.ps1` and
`SHA256SUMS` with `.github/scripts/LocalAIRelease.psm1`.

Leave v1.0.0 and v1.0.1 as they are. The `verify` job also runs when a release is edited, and
those two releases attest only their zip, so marking one as a pre-release would fail that run.

## Release contract

[docs/release-contract.md](docs/release-contract.md) holds the rules that whatever installs or
updates the launcher from a release relies on. A change to one of them is a MAJOR change.
