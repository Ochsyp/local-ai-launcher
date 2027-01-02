# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Each version is the GitHub release
`vX.Y.Z`.

## [Unreleased]

## [1.5.0] - 2027-01-02

Update if you use the file tools, which let the chat model read one folder. Until now, one crafted
search pattern could block them for minutes, and a file that the model reads could talk it into
one. This release makes that block much shorter.

`local-ai update` installs the new launcher and the new files server, and asks once. If you do not
use the file tools, nothing changes for you.

### Changed

- The files server is `@modelcontextprotocol/server-filesystem` 2.6.0. It serves the same tools.
- `read_text_file` refuses to return a whole file over 4 MiB, or one that looks binary, such as
  UTF-16 text, which came back garbled before. The model can still ask for the head or tail.
- The rest of 2.6.0 concerns tools that the launcher hides and options that it never uses.

### Security

- A crafted `search_files` pattern could block the file tools for minutes. A file that the model
  reads could talk it into one. Most of that was GHSA-p9q2-3w37-w9wr, fixed in minimatch 11.0.25.
- The worst pattern tried now blocks them for 13 s instead of 114 s in a folder of 30 files. In a
  large folder it can still take minutes.
- File names with many different characters could use up the files server's memory
  (GHSA-69rp-mmxg-f33g). The lockfile's `@isaacs/nonrecursive-glob-match` 1.1.15 fixes that.
- minimatch 11.0.25 also fixes GHSA-x3pc-7mcg-p4r2, GHSA-49wm-jrhm-7jr8 and GHSA-2mvf-44v5-7m6v.
  They need options that the files server does not set.
- The lockfile now holds brace-expansion 5.1.6, which minimatch 11.0.25 needs. With the file tools
  on, `update` installs all of this.

## [1.4.0] - 2026-12-26

### Migration

- Only if your `settings.psd1` sets `Files.DisabledTools`: add `delete_file` and
  `delete_directory` to it, best before you update. Until both are there, 1.4.0 refuses the
  settings, and `update` leaves the installed version as it is.

### Changed

- The files server is `@modelcontextprotocol/server-filesystem` 2.5.0, with `diff` 9. It still
  offers the same five read-only tools. Its two new tools, `delete_file` and `delete_directory`,
  are withheld by `--read-only` and hidden by `Files.DisabledTools`.
- `list_directory` marks a link to a folder inside `Files.Root` as `[DIR]`, where it said `[FILE]`.

### Fixed

- The launcher itself now refuses PowerShell 7 before 7.5, as `install.ps1` does, and changes
  nothing. Before, a git clone ran on 7.0 to 7.4, where `update` found Open WebUI's cut-off changed
  on every run. Windows PowerShell 5.1, which `local-ai.cmd` runs, is not affected.

### Security

- `read_text_file` with `head` or `tail` no longer keeps the files server busy for many seconds on
  a large file with very long lines (GHSA-rppc-7pwm-qf4p, fixed by 2.5.0). With the file tools
  on, `update` installs the fix.

## [1.3.1] - 2026-12-19

### Changed

- Repository standard 2.2.2: the copies and blocks of this release.
- On Linux, `install.ps1` needs PowerShell 7.5 or later, which the launcher has needed since 1.3.0,
  and refuses an older one before it changes anything.
- The documents say each fact of the Linux install once, with links to it elsewhere: the tools
  `install` downloads, the folders, `ollama serve`, the menu entries and the release install.

### Fixed

- On Linux, one launcher run at a time now holds across terminal windows too. A `start` in another
  window stops at once, and the other verbs wait for the run before them. Before, each terminal
  window had a lock of its own.
- The documents now match the launcher on Linux: the Ollama it runs, the folders of its files and
  logs ([Where data lives](docs/reference.md#where-data-lives)), and Linux among the PCs it is for.
  A few places that disagreed now agree.

### Security

- On Linux, the launcher creates its data folder `~/.local/share/local-ai` and the folder of Open
  WebUI's backups for your user alone (mode 0700). A folder that already exists keeps its mode;
  [Where data lives](docs/reference.md#where-data-lives) says how to make it private.

## [1.3.0] - 2026-12-18

Linux is new in this release. The launcher runs the whole stack there without root, from a
release install or a git clone: chat, images on an NVIDIA graphics card, the file tools and menu
entries.

On Linux you need:

- PowerShell 7, `git`, `tar`, `zstd` and `setsid`, from your distribution;
- the NVIDIA driver, version 580 or newer for images.

`install` downloads the rest:

- Ollama, uv and, for the file tools, Node.js, each checked against its SHA-256;
- through uv, Python 3.12 for Open WebUI and the file tools, and Python 3.13 for ComfyUI;
- the Python packages of Open WebUI and ComfyUI, with PyTorch and NVIDIA's CUDA libraries at the
  versions PyTorch pins;
- the chat model and the image checkpoint, as on Windows.

To see that images run on the graphics card, look for `Device: cuda:0` and `Prompt executed in`
in ComfyUI's log; see [Images](docs/services.md#images).

### Added

- On Linux, `shortcuts` and `install.ps1 -Shortcuts` make menu entries, which `update` and
  `uninstall` handle; see [Start menu shortcuts](docs/reference.md#start-menu-shortcuts).
  `systemd-inhibit` keeps the PC awake during `install` and `update`; `status` checks Linux.
- Install from a release on Linux: `install.ps1` runs in PowerShell 7, and `update`, `-Rollback`
  and `uninstall` handle that install; see [On Linux](docs/install.md#on-linux). The release zip
  now holds `local-ai`.
- The file tools on Linux, on a pinned Node.js that `install` downloads, `update` moves and
  `uninstall` removes. `start` checks `Files.Root` with Linux rules; see
  [The folder check](docs/file-tools.md#the-folder-check).
- The live check of the files server runs in Linux CI too, on the Node.js and uv the launcher
  downloads there.
- Images on Linux: `install`, `start`, `stop`, `status`, `update` and `uninstall` handle ComfyUI
  and the image gate there too. `install` checks that the NVIDIA driver is new enough for the
  CUDA of the pinned PyTorch, and takes `git` from the distribution.
- `update` and `uninstall` on Linux. `update` brings uv and Ollama to their pins, and goes back
  to the old Ollama when the new one does not answer. `uninstall` removes the uv and Ollama that
  `install` downloaded.
- On Linux, `install-stamp.json` records the uv and Ollama that run, so a pull that changes a pin
  leaves them running until `update`. `status` shows the difference.
- On Linux, `uninstall -RemoveData` checks each folder with Linux rules before it deletes it, and
  deletes the settings folder too.
- On Linux, `install` removes the uv and Ollama versions it downloaded before, once the pinned
  ones are in place. It keeps a folder that a program still runs from.
- The groundwork for Linux: the module asks one function which platform it runs on. A verb that
  does not run on Linux yet says so there and changes nothing.
- Chat on Linux, from a git clone: `./local-ai install`, `start`, `stop` and `status` run Ollama,
  `local-chat` and Open WebUI without root. Images, the file tools and the other verbs come later.
- On Linux, `install` downloads uv and Ollama into the data folder's `tools` folder. The `Tools`
  table of `config/defaults.psd1` pins each by version, URL and SHA-256.
- On Linux, `start` runs `ollama serve` on `127.0.0.1` in a session of its own, and `stop` ends
  its process group: SIGTERM, then SIGKILL. An Ollama that already answers is left alone.
- The `local-ai` script runs the launcher in PowerShell 7 on Linux. It stays out of the release
  zip until a release installs on Linux.
- On Linux the launcher keeps its data in `~/.local/share/local-ai` and its settings in
  `~/.config/local-ai`, or below `XDG_DATA_HOME` and `XDG_CONFIG_HOME` when those are set.
- `config/defaults.psd1` has a `Linux` table with the folders that differ there. On Linux a
  folder setting must be a full path starting with `/`.
- CI runs the Pester tests that hold on Linux in PowerShell 7, on GitHub's Ubuntu runner, as the
  stage `system`. Tests tagged `Windows` run only on Windows.

### Changed

- On Linux, a port check that needs only the listening addresses no longer looks for the owner in
  every process's open files.
- Repository standard 2.2.1: the copies and blocks of this release.
- The README is short and keeps the steps a user takes. The details moved to pages under `docs/`,
  which the release zip holds: install, services, file tools, settings, updates and reference.
- They moved word for word first, then became lists and tables. The release contract moved from
  CONTRIBUTING.md to `docs/release-contract.md`.
- The documents say each of seven points once and link to it from the other pages.
  `tests\requirements.txt` says that Dependabot moves the packages aiohttp and yarl pull in.
- Dependabot leaves aiohttp and yarl in `tests\requirements.txt` alone; they stay at the versions
  of ComfyUI's venv, which runs the image gate.
- `update` no longer makes a ComfyUI venv on the Microsoft Store Python anew. `install`, `start`,
  `status` and `update` stop on such a venv with one message that says to delete it and run
  `local-ai install`.
- `uninstall` no longer removes a `<ComfyUI.Dir>.local-ai-old-venv` folder, which an older
  launcher's interrupted `update` could leave. Delete it by hand if it is there.
- The docs no longer explain how to run launcher 1.1.0 and older from PowerShell 7.
- The tests of the files server's live check keep only what CI's live run cannot show. They check
  that it fails, with the right advice, when the server or the restart is wrong.
- The comment above `Files.ServerVersion` in `config/defaults.psd1` keeps what you need to choose
  a value. Its account of the server's releases moved here; the next bullets add what earlier
  entries lack.
- 2.4.2 holds the path-check fixes of every release from 2.0.1 on, GHSA-7rgq-gccq-qphx and
  GHSA-4gxg-m5jx-9j57.
- 2.4.2 also fixes GHSA-74fx-4rhc-wgcp, GHSA-wvx6-97c6-mr3g, GHSA-xchx-7969-4mm4 and
  GHSA-v9mf-5f74-gfqh. They concern `--read-only-dir`, which the launcher never passes, and
  allowed folders whose names are not UTF-8.
- Since 2.1.0 the server serves a path that spells Root in another letter case, and
  `get_file_info` has a `hardLinks` line.
- Since 2.3.0 the description of `list_directory` names the hidden `list_directory_with_sizes`
  and `directory_tree`.
- The server's `file://` resources and `--confine-roots` go unused, since mcpo 0.0.20 serves only
  tools and offers no MCP Roots.
- The README's check of `install.ps1` prints `True` when its SHA-256 matches its line in
  `SHA256SUMS`, instead of two values to compare by eye.
- Repository standard 1.5.0: the copies and blocks of this release.
- The standard no longer sets a Dependabot cooldown, so the files server and the test packages
  lose theirs, which was 14 days in 1.2.1.
- The README and SECURITY.md explain each topic once and link to each other.
- SECURITY.md holds what the stack trusts and protects, the README how to use it, and
  CONTRIBUTING.md how to check a change. The README's *Where the details are* points to SECURITY.md
  and CONTRIBUTING.md.
- A second pass folds what README, SECURITY.md and CONTRIBUTING.md said twice, and keeps every
  fact. A warning stays where the reader acts, and the release contract stays complete.
- The README's *What can go wrong* links each symptom to its section. The PowerShell 7 advice
  moved to *Where to run it*.
- The files server is `@modelcontextprotocol/server-filesystem` 2.4.2, with
  `@modelcontextprotocol/server` and `core` held at 2.4.0.
- Since 2.4.0 the files server can also serve HTTP on a port. The launcher never turns that on,
  so the server still talks only to mcpo over stdio and opens no port.
- Its HTTP code loads at every start all the same, and with it three new packages:
  `@modelcontextprotocol/node`, `@hono/node-server` and `hono`.
- `install` updates the files server and wants about 20 MB free for it.
- New versions no longer have to be 14 days old before the launcher takes them. The pins stay
  exact, and the lockfile keeps an integrity hash for every package.

- The files server is `@modelcontextprotocol/server-filesystem` 2.4.3. It serves the same tools,
  and `search_files` is about as fast again as in 2.4.1.
- In 2.4.3 `search_files` skips a subfolder that another program swaps for an outside link
  during a search. 2.4.2 listed it, with the error of the link's target.
- 2.4.3's other fixes concern `edit_file`, which the launcher hides, and `--read-only-dir`, which
  it never passes; the latter completes GHSA-xchx-7969-4mm4.
- SECURITY.md says that the files server's check goes by path, so a file another program moves
  or links into the folder is in reach.

- The repository's layout moved from CONTRIBUTING.md to the README, one line per folder.

### Fixed

- In PowerShell 7, `status` advised to restart Open WebUI right after every `start` with images,
  and a second `start` warned that its settings differ. The image workflow is now written with
  its keys in a fixed order, so `start` and `status` compute the same settings.
- The tests could reach the real folders of the user who ran them. A stand-in for `uv` left an
  empty `.venv` in `~/ComfyUI`, and transcripts went to the real temp folder. Every test file now
  refuses to run unless `tests/run-checks.ps1` gave it scratch folders.
- `tests\run-checks.ps1` fails when Pester runs no test: no test file found, a `-Filter` that
  matches none, or every test skipped. It used to end with 0 then.
- On Linux, `start` gave a service each variable its settings set to `''` as an empty variable,
  where Windows leaves it out. Open WebUI then read `DATABASE_URL` as empty and did not start.
- On Linux, a name in a service's environment, `OpenWebUI.Env` included, matches the variable in
  any case, as on Windows: `database_url` replaces or removes `DATABASE_URL`.
- On Linux, `install` asks an Ollama that already answers, such as a system service, whether it
  holds the chat model before it checks the free space for downloading it.
- On Linux, the free-space check follows symlinks, so a folder linked to another disk is checked
  on that disk.
- On Linux, a test of `stop` sent SIGTERM and SIGKILL to PID 4242 of the computer the tests ran on.
  The stop tests now mock every signal to a process they did not start.
- On Linux, a `local-ai-tool.json` that does not read no longer stops `install`. The pinned tool
  is downloaded again, and an earlier folder stays with a warning.
- On Linux, `install` finds the current tool folder by its name, also when the tools path has a
  trailing or doubled slash.
- On Linux, the long-path form of a path no longer puts `\\?\` in front of it, and `update`
  reads Open WebUI's packages from `bin/python`.

### Security

- server-filesystem 2.4.0 and 2.4.1 fix GHSA-rq2p-q7c4-6g27: a folder swapped for a link between
  the server's check and its listing could reveal the names of entries outside `Files.Root`.
- On Windows, 2.4.1 only narrows that race, as for reads.
- server-filesystem 2.4.2 fixes GHSA-6ffx-f875-85xq: errors about links named files outside
  `Files.Root`.
- Its other fixes concern `--read-only-dir` and allowed folders whose names are not UTF-8, which
  the launcher does not use.
- The files server's lockfile holds minimatch at 11.0.10, which fixes GHSA-3924-r96c-gp9w.
- In that flaw, a `__proto__` key in the options of one `minimatch()` call could change how its
  shared cache matches the same pattern for later calls.
- The files server passes only fixed options, so its search and listing tools could not reach it.

## [1.2.1] - 2026-11-28

### Changed

- Repository standard 1.4.0: the copies and blocks of this release.
- Repository standard 1.3.1: the copies and blocks of this release.
- CI installs the image gate's test packages with the hashes of their files, and as wheels only:
  `tests\requirements.txt` lists aiohttp and yarl and every package they pull in, resolved as of
  `ComfyUI.ExcludeNewer`. The test helpers that the split of the module tests left duplicated
  live in `tests\LocalAI.TestSetup.ps1` now.

### Fixed

- A failed save no longer loses `state.json`, `install-stamp.json` or the file `current`. When
  Windows has removed the old file but cannot move the new one into place, as when a scanner holds
  it, the launcher moves the new file there, or keeps it as `.tmp` and names it in the error.
- A failed Git install no longer stops `install` before the chat model and Open WebUI. Git, which
  only ComfyUI needs, now comes with the images, after the chat model, Open WebUI and the file
  tools. When its install fails, `install` sets up chat anyway, warns `Images are not set up: ...`
  and ends with exit code 2 instead of 1, as the README says. `start` then brings up chat with
  images off until an `install` succeeds. With `Images.Enabled = $false` nothing changes.
- The README, CONTRIBUTING and SECURITY now match the code where they had drifted. A set
  `Ollama.Url` must name the server `OLLAMA_HOST` names. The advice for an Ollama that listens
  beyond loopback includes `OLLAMA_HOST`. The release job that writes the draft runs the
  standard's `release-draft`. Smaller drifts are corrected as well.

## [1.2.0] - 2026-11-26

### Added

- The README has a section "Who it is for" after its introduction, and "What can go wrong" after
  "Logs": a list of known problems, each with its cause, its fix and the section that explains it.

### Changed

- Open WebUI and the `hf` CLI install their dependencies as they stood at a fixed time, as mcpo
  and ComfyUI already do: the new settings `OpenWebUI.ExcludeNewer` and `HfCli.ExcludeNewer`, one
  minute after each pinned release. `install-stamp.json` records Open WebUI's, `status` shows when
  it differs, and `update` then reinstalls the same Open WebUI version, after a backup. Installs
  from before this release recorded none, so the first `update` reinstalls Open WebUI 0.12.4 once;
  until then `status` reports Open WebUI's packages as not matching the pin and asks for `update`.
- Repository standard 1.2.0: the copies and blocks of this release.
- README, CONTRIBUTING, SECURITY and the code's comments say the same in plainer words, and the
  README's sections follow the order install, use, check. No command, setting or behaviour changes.
- The README's repository layout lists the live check of the files server and the workflows. The
  packaged-app warning names no app, and the pin comments in `config\defaults.psd1` give the
  current reason only; this changelog keeps the history.
- The configuration tests check what must hold across files, such as package.json naming
  Files.ServerVersion and each npm override fitting the range of the package that asks for it,
  instead of repeating each pinned version, so a plain version bump no longer changes a test.
- The privacy exemptions for the made-up values of the module's tests cover
  `tests\LocalAI*.ps1` instead of `tests\LocalAI.Tests.ps1` alone, ready for that file's split
  by area. They exempt the same three values as before.
- The module's Pester tests are split by area into seven files, `tests\LocalAI.<Area>.Tests.ps1`,
  which share `tests\LocalAI.TestSetup.ps1`; every test stays. The one file had grown to 1,092 KB,
  so `.github\standard.conf` no longer raises the hooks' 1,024 KB limit for it.

### Removed

- The release functions that nothing has run since the repository standard took over the
  release checks: the full build and the version check run by hand, with their checks of
  VERSION, CHANGELOG.md, the notes and the tags, and their tests. Releases build as before.

## [1.1.1] - 2026-11-25

### Fixed

- `local-ai.cmd` run from PowerShell 7 failed as soon as a verb hashed a file, such as `update`
  right after its download, with "The term 'Get-FileHash' is not recognized". PowerShell 7's
  module path names its own modules first, cmd.exe handed it on to Windows PowerShell, and Windows
  PowerShell cannot load those modules. `local-ai.cmd` now clears the path, so Windows PowerShell
  builds its own; `install.ps1` and `update`'s handover start Windows PowerShell without it too.
  For 1.1.0 and older, run `cmd /d /c "set PSModulePath=& local-ai update"` from PowerShell 7.

## [1.1.0] - 2026-11-25

### Added

- `status` adds an advice line when a running mcpo, ComfyUI or Open WebUI still uses older
  settings than `start` would give it now, and names the command that fixes it: `local-ai start`
  for the file tools, which restarts mcpo, else `local-ai stop`, then `local-ai start`. Open
  WebUI is compared only while every other service runs, as its settings depend on them. The
  exit code stays as it is. `-Json` gives each service `settingsCurrent`: true, false, or null
  when status cannot tell.
- CI now installs the pinned mcpo and files server on a clean Windows runner, starts them with the
  launcher's settings on a temporary folder, and fails unless they offer exactly the five read
  tools and that one folder. It uses uv 0.13.7, pinned with a hash in
  `tests/requirements-live.txt`, only in CI. Nothing changes in what the launcher does or ships.
- The CI live check also restarts the real mcpo: it changes `Files.Root` to a second folder and
  fails unless `start`'s own code stops the running mcpo without an error, starts it again, and
  the new mcpo serves only the new folder.
- The CI live check also starts the real mcpo once with no hidden tools, so that only the files
  server's `--read-only` withholds any, and fails unless it offers exactly its ten read tools. A
  server version whose flag lets a write tool through now fails in its own pull request.
- The Start menu shortcut Update Local AI, which runs `local-ai.cmd update`. `local-ai
  shortcuts` creates it beside Start, Stop and Status Local AI, and `uninstall` and
  `shortcuts -Remove` remove it with them. The refusal inside a packaged app and its line in
  `status` name it too.
- When `update` makes another launcher version active and the Start menu folder holds the
  Start Local AI shortcut of that install, it brings the shortcuts up to date as `local-ai
  shortcuts` does, so an existing install gets Update Local AI with its next update. When that
  fails, `update` warns and returns 2. Shortcuts that point at a git clone or another folder
  stay as they are.

### Changed

- Repository standard 1.1.0: the copies and blocks of this release.
- Releases now follow the repository standard's release flow: its `release.yml` builds on
  Windows through `ci/release-build.ps1`, which runs the launcher's own zip build, and attests all
  three assets, the zip, `install.ps1` and `SHA256SUMS`, where only the zip was attested before.
  The assets, their names, the zip and its manifest stay as they were, so `update` and
  `install.ps1` check new releases as before. A draft that needs a fix gets a pull request from
  `fix/release-X.Y.Z-<slug>`, then Run workflow on `main`.
- `local-ai.cmd` pauses after `update`, as after `status`, so its result stays readable in a
  window that a shortcut opened. With `-Json` it still never pauses.
- The line `start` prints when a newer launcher is out also names the Start menu shortcut
  Update Local AI. When `start` printed it and ends with exit code 0, it waits for a key, so a
  window that a shortcut opened stays open to read it. It never waits when its input or output
  is redirected, as with `cmd /c "local-ai start < NUL"`, or when the `powershell.exe` that
  runs `src\local-ai.ps1` has `-NonInteractive`. As before, `start` prints the line only when
  its check runs, at most once per `Launcher.CheckIntervalHours`.
- The file tools run `@modelcontextprotocol/server-filesystem` 2.3.0, where 1.0.1 ran 2.1.0. It
  adds the write tools `append_file` and `copy_file`, which `Files.DisabledTools` hides and the
  settings check requires hidden, so a `settings.psd1` that sets `Files.DisabledTools` must name
  both. The five offered tools mostly answer as before:
  - `search_files` names the folders it could not read, and fails on a pattern over 64 KB or
    with more than 256 extglobs in one part instead of finding nothing. A plain exclude name
    leaves out that folder at any depth.
  - `read_text_file` takes `head` and `tail` as whole numbers and returns nothing for 0.
  - A path through a dangling link reports a broken link. A path that starts with `~\` means
    your home folder, which the file tools refuse unless it lies in `Files.Root`.
  - On Windows the server refuses a path that names an NTFS alternate data stream, such as
    `file.txt:Zone.Identifier`, which it read before, or that has a part which is a device
    name, such as `aux.txt`, or ends in a dot or a space. `start` refuses a `Files.Root` whose
    own path holds such a name, since the server would answer no request there.
  - It cannot read a file in a folder whose path is longer than 258 characters, since Windows
    does not let it enter such a folder.

  The server no longer needs glob, so its npm override is gone and the install is about 6 MB
  smaller. Where the file tools are set up, `local-ai update` runs npm ci again with the new
  lockfile.
- Repository standard 1.0.1: adopted, with the hooks, checks, workflows and blocks.
- `start` restarts an mcpo from an earlier start when its settings changed, and says so, so a
  new `Files.Root`, `Ports.Files` or `Files.DisabledTools` applies in that start. It used to
  leave the file tools off for that start, or keep the old settings without a word. It also
  restarts mcpo when `install` replaced the files server under it. A file-tool call running at
  that moment fails. An mcpo started by an older launcher restarts once. Open WebUI is not
  restarted, so a new `Ports.Files` or `files.key` still needs `local-ai stop`.

### Fixed

- `stop` no longer says in red that a service could not be stopped, and returns 1, when it did
  stop. taskkill exits 255 when a process of the tree ended by itself first, as uv's `mcpo.exe`
  does once its Python is killed, and `stop` took that for a failure and kept the record until a
  second `stop`. It now waits as after any other kill, and still fails when the process or its
  port outlives that wait.
- `stop` no longer fails when the service ended but another program took its port in the
  meantime. It reports the service stopped, names the program that holds the port and drops
  the record, and `start` then names that program when it needs the port. A program that started
  before the kill, or whose start time cannot be read, may still belong to the service, so `stop`
  waits for it and fails as before.
- `start` no longer records a service's window process with the wrong program path. About one
  start in twenty read the path while the new process had loaded only `ntdll.dll`, and every
  later check then took that process for gone: a service that `start` gave up on kept running,
  and `stop` ended a service only through the record of its listening process. `start` now records
  the `cmd.exe` it starts. The CI live check found this.

### Security

- The files server's lockfile takes server-filesystem 2.3.0, minimatch 11.0.8 and
  brace-expansion 5.0.13. They fix advisories published on 2026-11-10 and 2026-11-11 that npm
  audit and Dependabot do not list yet:
  - GHSA-p9cv-8g75-4xcg: `read_text_file` checked a path, then opened it again by name, so a
    program that writes in the folder could swap in a link to a file outside it. 2.3.0 opens the
    file inside the folder it checked. On Windows that only narrows the race.
  - GHSA-7m4x-rv66-mxhh: the same race in `move_file`, which the launcher hides.
  - GHSA-hqmv-qgp3-jx75 and GHSA-cf2h-pxjq-68xw in minimatch, and GHSA-6jwq-xf8q-xcwh in
    brace-expansion: a `search_files` pattern from the model could use up the files server's
    memory or CPU.
  - GHSA-c859-jr93-m5j4 in minimatch's `escape()`, which the server does not call.

  The maintainer took these three versions before they were 14 days old, as was
  `@isaacs/nonrecursive-glob-match` 1.1.0, which minimatch 11.0.8 needs. npm overrides hold
  minimatch and brace-expansion at the fixed versions.
- `start` runs the files server with `--read-only`. The server then withholds every tool it does
  not mark read-only before mcpo connects, so a write tool a later release adds is not offered
  even before `Files.DisabledTools` names it. `Files.DisabledTools` and the route check at
  `start` stay as a second guard.

## [1.0.1] - 2026-11-11

### Changed

- `install.ps1` names `local-ai status` as the next step, instead of `local-ai install`, when
  `install-stamp.json` in `%LOCALAPPDATA%\local-ai` records the parts already, as on a PC that
  ran the launcher from a git clone.

### Fixed

- A program the launcher runs in its own console window, such as winget, `ollama pull` or
  `npm ci`, no longer loses its exit code when it ends within moments of starting. Windows
  PowerShell's `Start-Process` gave no handle to such a program in time, so the step failed with
  an empty exit code.

## [1.0.0] - 2026-11-11

The launcher was redesigned. These entries compare it with the earlier set of scripts.

### Added

- One launcher, `local-ai.cmd`, with the verbs `install`, `start [-NoBrowser]`, `stop`,
  `status [-Json]`, `update [-Tools]`, `uninstall [-RemoveData]` and `shortcuts [-Remove]`.
  Without a verb it runs `start`. It exits with 0 when done, 1 on a failure and 2 on warnings.
- `config\defaults.psd1`, which holds every default and every version pin.
  `%LOCALAPPDATA%\local-ai\settings.psd1` overrides it key by key. An unknown key or a value of
  the wrong kind is an error.
- Version pins: Open WebUI 0.12.4 on Python 3.12, ComfyUI v0.42.5 at commit `483dae4`, mcpo
  0.0.20 and `@modelcontextprotocol/server-filesystem` 2.1.0. The image checkpoint is pinned to
  a revision.
- SHA-256 checks for the chat model, its vision projector and the image checkpoint.
- The chat model `local-chat`, built from `config\local-chat.Modelfile` with a context of 32768
  tokens. It keeps the model's vision projector, so it reads images.
- The image gate, `src\image_gate.py`. Before each image it unloads `local-chat` from Ollama, so
  the image does not share the GPU's memory with the chat model.
- Optional read-only file tools: mcpo and the MCP files server let the model read one folder,
  `Files.Root`. `start` checks the folder before each start. The files server's `search_files`
  stops with an error after visiting more than 100000 entries.
- `update`, which shows a plan, backs up Open WebUI's data, brings each part to its pin, checks
  the stack and rolls Open WebUI back when the new version fails.
- `uninstall`, which removes the shortcuts, the uv tools, ComfyUI's `.venv`, the files server
  and `local-chat`. It keeps Ollama, uv, Git, Node.js and your data. `-RemoveData` also
  deletes the data folders.
- `status`, which reads only and reports the services, pins and logs. Its doctor checks cover
  the PowerShell version, Group Policy execution policies, launcher files with the download mark
  and the page file. `-Json` prints one line of JSON.
- The Start menu shortcuts Start Local AI, Stop Local AI and Status Local AI.
- A guard that refuses every verb but `status` when Windows would redirect the launcher's
  folders into a packaged app's private store.
- A lock, so only one launcher run changes the stack at a time.
- Service logs and a transcript of each run in `%LOCALAPPDATA%\local-ai\logs`. The
  transcripts of `status` and `uninstall` go to `%TEMP%`.
- CI: `.github/workflows/ci.yml` runs PSScriptAnalyzer, the Pester tests and the image gate
  tests on `windows-latest`. `tests\run-checks.ps1` runs the same checks locally.
- `CONTRIBUTING.md`, a pull request template and two git hooks in `.githooks`: every change
  reaches `main` through a reviewed pull request, and the hooks refuse commits and pushes to
  `main`.
- Releases. A pull request that adds or raises `VERSION` and moves the `[Unreleased]` entries
  under `## [X.Y.Z] - YYYY-MM-DD` makes `.github/workflows/release.yml` build
  `local-ai-launcher-X.Y.Z.zip`, `SHA256SUMS` and a build provenance attestation, and create the
  draft release `vX.Y.Z`, which the maintainer publishes. CI checks `VERSION` against the
  CHANGELOG, and a pull request that changes the release tooling or `VERSION` gets a dry run of
  the build. CONTRIBUTING.md describes the steps and the release contract, and the README how to
  check a download.
- `status` names the launcher's version from `VERSION`, and `-Json` reports it as
  `launcher.version`, which is null in a git checkout before the first release.
- Release installs that update themselves. `install.ps1`, which every release also attaches,
  installs the latest release, or `-Tag vX.Y.Z`, into `%LOCALAPPDATA%\Programs\local-ai-launcher`:
  the release in `versions\vX.Y.Z`, the file `current` that names it, and a `local-ai.cmd` that
  runs the version `current` names. `-AddToPath` adds that folder to the user Path, and
  `-Shortcuts` creates the Start menu shortcuts. It runs as a file or as `irm <address> | iex`,
  and refuses inside a packaged app.
- `update` first brings a release install to the latest release: it checks the release on
  GitHub, puts it into `versions` and hands over to it. The new version's plan starts with the
  line `Launcher: vOLD -> vNEW` and asks once. `update -Rollback` returns to the version before,
  which stays in `versions`. `start` checks for a newer release at most once a day and prints one
  line when one is out. A git checkout never updates its own code.
- `status` says how the launcher is installed and, for a release install, checks the active
  version against its manifest, names the version kept for a rollback and the latest release the
  last check found. `-Json` adds `launcher.kind`, `launcher.latest`, `launcher.checkedAt`,
  `launcher.updateAvailable` and `launcher.checkError`.
- The `Launcher` settings `Repo`, `CheckForUpdates`, `CheckIntervalHours`, `KeepVersions` and
  `RequireImmutable`.
- Releases also attach `install.ps1`, the zip's `src\install.ps1`. `SHA256SUMS` lists it, and the
  check of a published release compares it with the zip.

### Changed

- Open WebUI runs on Python 3.12 instead of 3.11.
- Open WebUI takes its settings from its environment at every start. Changes in *Admin
  Settings* revert at the next start, so put lasting settings in `OpenWebUI.Env`.
- Open WebUI lists only `local-chat`.
- ComfyUI runs from its pinned tag with core nodes only and with `--offline`. Its images go to a
  preview node, which ComfyUI keeps only in its temp folder until its next start.
- `stop` stops only the services that `start` recorded, instead of whatever listened on the
  ports.
- `stop` also quits the Ollama app when the launcher started it, and leaves an Ollama that
  already ran alone. It keeps the app running, and says why, while another program has a model
  loaded in it or is still connected to it, while the Ollama window is open, or while the app
  runs in another Windows session. It asks the app to quit as its tray icon does, and ends it
  with `taskkill /T /F` only when it has no window to ask or does not quit within 20 s.
  `update` and `uninstall` keep Ollama while they need it: `uninstall` quits the app at its end,
  and `update` quits only an app that it started itself, unless the stack runs at its end.
- When Ollama does not answer, the launcher starts the Ollama app itself, with the arguments
  the `ollama` program uses (`--hide --fast-startup`), instead of through `ollama list`, and
  records it in `state.json`. That includes the app Ollama's installer starts when `install`
  installs Ollama, and the one it starts again when `update -Tools` upgrades an app the
  launcher started. An app it cannot tell apart from another, or one started through
  `ollama list`, is not recorded, and `stop` leaves it running. It only waits, and starts
  nothing, while Ollama's installer runs, when `Ollama.Url` names another computer, or while
  another program holds its port.
- `status` says whether the launcher started the Ollama app, so that `stop` quits it, and notes
  a record of an app that no longer runs, or of one for another server than `Ollama.Url` names.
  `-Json` reports `ollama.startedByLauncher`, `ollama.appPid` and `ollama.appStartedUtc`.
- Ollama pulls the chat model from Hugging Face itself.
- The logs moved out of the Open WebUI and ComfyUI folders.
- `start` no longer points Qwen Code at the model. Run
  `ollama launch qwen --model local-chat --config --yes` once instead.
- Open WebUI, ComfyUI and the image gate no longer inherit the whole environment of the window
  that runs `start`, only an allow-list. `OpenWebUI.InheritEnvironment` and
  `ComfyUI.InheritEnvironment` name more variables, such as `HTTPS_PROXY`, for Open WebUI and
  for ComfyUI. `start` warns when an Open WebUI or a ComfyUI that it reuses inherited other
  variables.
- The git history was rewritten on 2026-10-31 and the GitHub repository was recreated. Example
  paths, addresses, host names and hardware details in the tests, comments and README were
  replaced with neutral values, and commit dates are recorded in UTC. Every commit ID changed:
  re-clone, or reset an existing clone with `git fetch` and `git reset --hard origin/main`. Do not
  pull or merge the old history.
- `update` reads `install-stamp.json` before it waits for Ollama, so it no longer starts the
  Ollama app only to say that `install` must run first.
- For a release install, the Start menu shortcuts run `local-ai.cmd` in the install folder. Its
  `uninstall` also removes that folder's entry from the user Path and deletes the folder once the
  window has closed.

### Removed

- The scripts `start-local-ai.ps1`, `start-local-ai.cmd`, `stop-local-ai.cmd`,
  `install-agent.ps1`, `install-shortcuts.ps1` and `local_agent_pipe.py`.
- The Local Agent pipe, which ran Qwen Code inside Open WebUI. Coding tools use Ollama's
  OpenAI-compatible API at `http://127.0.0.1:11434/v1` instead.
- Running Open WebUI with `WEBUI_AUTH` set to `False`. The launcher sets it to `True`.

To move from the earlier scripts, run `local-ai install`, then `local-ai update`. `update`
backs up Open WebUI's data first, then moves Open WebUI to 0.12.4 on Python 3.12. The data
folder that the earlier scripts made holds the account `admin@localhost` with Open WebUI's
default password, as they ran Open WebUI without sign-in. Sign in and change the password
at once. Run `local-ai shortcuts` to replace the old Start menu shortcuts. Delete the Local
Agent function in Open WebUI under *Admin Panel > Functions*; the launcher does not remove it.
`Model.SupersededAliases` is empty by default. To have `status` and `update` offer to remove
the old alias, set it in `settings.psd1` to
the name that the earlier scripts gave it, such as `@('old-chat')`.

When the earlier scripts made ComfyUI's `.venv` on the Microsoft Store Python, `update` also
makes it anew on a uv-managed Python; the Fixed entry below says how.

Open WebUI variables set in your Windows user environment, such as `WEBUI_NAME` or
`RAG_EMBEDDING_MODEL`, no longer reach Open WebUI. Put them in `OpenWebUI.Env` in
`settings.psd1`. The same goes for the variables that hold Open WebUI's own keys, such as
`WEBUI_SECRET_KEY`. Without it, Open WebUI makes a new key, which signs everyone out, and it
can no longer read what it encrypted with the old one, such as MFA secrets. If you set
`WEBUI_SECRET_KEY` in Windows, add its name to `OpenWebUI.InheritEnvironment` instead, which
keeps the key out of `settings.psd1`. Names that a proxy needs, such as `HTTPS_PROXY` or
`SSL_CERT_FILE`, go in `OpenWebUI.InheritEnvironment` or `ComfyUI.InheritEnvironment`. A
service that an earlier start left running keeps the environment it started with, so run
`local-ai stop`, then `local-ai start`.

### Fixed

- Each verb keeps its newest 20 transcripts also where Windows creates the new transcript file
  late, as on GitHub's hosted runners, where one more was kept.
- ComfyUI's `.venv` no longer stays on the Microsoft Store Python when `install` found it there,
  as in a venv that the earlier scripts made. Launches of the Store Python can fail or hang
  until Windows restarts, and ComfyUI and the image gate, which runs on the same venv, fail with
  them. `status` counts such a venv as a difference from the pins, and `start` and `install`
  warn about it. After a failed ComfyUI or image gate start, the repair hint names `update`
  instead of a reinstall that would launch the same Python. `update` makes the venv anew on a
  uv-managed Python 3.13: it moves the old venv aside to `<ComfyUI.Dir>.local-ai-old-venv`,
  installs the same pinned packages into the new one, which uv takes from its cache where it
  holds them, and deletes the old venv once the new one passes the torch check. When the new
  venv fails, it deletes it and moves the old one back. Models, input, output, user and
  custom_nodes stay; packages added to the venv by hand are not carried over. `uninstall`
  removes the new venv, and an old one that `update` left aside.

### Security

- Open WebUI asks for a sign-in, and sign-up closes after the first account.
- Open WebUI gets a content security policy that blocks content from other hosts, and HTML in
  answers runs no scripts by default. Web search, code execution and the update check are off.
- `local-ai.cmd` runs PowerShell with the execution policy `RemoteSigned` instead of `Bypass`.
- mcpo and the files server get only the environment variables that Windows, Python and
  Node.js need. Open WebUI, ComfyUI and the image gate get those that Windows and Python need.
  Open WebUI also gets the Hugging Face cache names and `HF_HUB_OFFLINE`, and ComfyUI the GPU
  and allocator names and `CUDA_PATH`. So a secret in another variable, such as
  `AWS_SECRET_ACCESS_KEY`, is in the environment of none of them. Code inside them still runs
  as your Windows user and can read your user variables in the registry. The Ollama app, which
  the launcher starts when Ollama does not answer, inherits the whole environment of that
  window until it quits; `stop` quits an app the launcher recorded unless it keeps it running
  for another program, its open window or another Windows session.
- Variables whose names end in `_TOKEN` or `_API_KEY`, and `PYTHONHOME`, `PYTHONPATH`,
  `PYTHONSTARTUP`, `PYTHONUSERBASE`, `NODE_OPTIONS` and `NODE_PATH`, reach no service, unless
  `OpenWebUI.Env` sets them for Open WebUI. The settings check refuses them in the
  `InheritEnvironment` lists.
- `.gitignore` also blocks mcpo's `files.key` and the `-wal`, `-shm` and `-journal` files of
  `webui.db`.
- The file tools are read-only and need an API key. `start` refuses a folder with names that
  look secret, such as `.env` or `*.key`, or with hard links to files outside it.
- The image gate refuses a request with a foreign `Host` or `Origin` header, and a browser's
  cross-site fetch.
- Dependabot also proposes updates for the files server's npm lockfile and the Python test
  requirements.
- Vulnerabilities are reported privately through GitHub's *Report a vulnerability* on the
  repository's Security tab, as SECURITY.md now says.
- gitleaks also scans the full history once a week. A push or pull request scans only its own
  commits, which the workflow comment and SECURITY.md now say instead of claiming a full scan.
- The files server's lockfile holds glob 14.0.3 and minimatch 11.0.3, through npm overrides, for
  GHSA-3g3m-2fjr-6pw4 (an aborted glob walk kept reading folders) and GHSA-g3hv-75wg-m249 (a
  minimatch pattern could grow into enough parts to use a lot of CPU and memory). glob 14.0.2,
  which Dependabot names as the fix, still bundles minimatch code from before the second fix.
  `@modelcontextprotocol/server-filesystem` 2.1.0, as 2.0.1, asks for glob 13 and minimatch 10,
  which have no fix. It never loads glob, and it calls minimatch without the optimization level that the
  flaw needs, so neither was reachable through the file tools. Where the file tools are set up,
  `local-ai update` runs npm ci again with the new lockfile.
- The launcher installs a release of itself only when it is tagged `vX.Y.Z`, is no draft or
  prerelease and is immutable, when its zip matches the digest GitHub lists, and when every file
  matches the manifest, which must name the commit of the tag. A failed check stops `update`
  before it changes anything. The extraction writes no more of an entry than the zip states for
  it. The `local-ai.cmd` of a release install runs only from its own folder, so a quoted
  `"local-ai"` that `cmd.exe` finds through the Path cannot run a version from the `versions`
  folder of the working folder. SECURITY.md describes what this trusts, also for
  `Launcher.Repo` and the one-liner.

[Unreleased]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.5.0...HEAD
[1.5.0]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.3.1...v1.4.0
[1.3.1]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/Ochsyp/local-ai-launcher/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/Ochsyp/local-ai-launcher/releases/tag/v1.0.0
