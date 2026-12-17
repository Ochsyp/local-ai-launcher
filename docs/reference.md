# Commands and status

This page is the reference for the launcher's verbs and what they report:

- [Running it](#running-it), [Commands](#commands) and [Exit codes](#exit-codes);
- [Start menu shortcuts](#start-menu-shortcuts);
- [What status checks](#what-status-checks), [Logs](#logs) and [Where data lives](#where-data-lives).

## Running it

`local-ai` works in any window once the launcher's folder is on your Path (see
[Install from a release](install.md#install-from-a-release)), and in `cmd.exe` in the launcher's
folder. Elsewhere run `local-ai.cmd` by its path. `local-ai.cmd` without a verb runs `start`.

The launcher's own messages write commands as `local-ai`. Write `local-ai` without quotes, and in
a folder you do not trust run it from PowerShell.
[Launcher updates](../SECURITY.md#launcher-updates) in SECURITY.md explains both.

`local-ai.cmd` sets the execution policy `RemoteSigned` for its own run only, so the PC's policy
stays as it is. The window pauses, so that a window a shortcut opened stays readable:

- after `status` and after `update`;
- after any exit code other than 0;
- after a `start` that reports a newer launcher, in the cases
  [The check at start](updates.md#the-check-at-start) gives.

With `-Json` it never pauses.

## Commands

| Command | What it does |
|---|---|
| `local-ai install` | Installs what is missing, as the settings ask. |
| `local-ai start [-NoBrowser]` | Starts the services of [What it runs](services.md#what-it-runs). |
| `local-ai stop` | Stops what `start` started and unloads `local-chat`. |
| `local-ai status [-Json]` | Reports what runs and what needs attention; see [What status checks](#what-status-checks). |
| `local-ai update [-Tools] [-Rollback]` | Updates a release install of the launcher, and the parts, after you confirm; see below and [Updates](updates.md). |
| `local-ai uninstall [-RemoveData]` | Removes what `install` set up, after you confirm; see [Uninstall](updates.md#uninstall). |
| `local-ai shortcuts [-Remove]` | Creates or removes the Start menu shortcuts; see [Start menu shortcuts](#start-menu-shortcuts). |

More on each:

- **`install`** never changes an installed Open WebUI version; that is `update`'s job.
- **`start`** runs `install` first when Ollama, the chat model or Open WebUI is not installed
  yet. A missing image or file part only turns that part off, with a warning. It opens the
  browser unless `-NoBrowser` is given, and prints the web address and the endpoint for coding
  tools.
- **`stop`**: which Ollama app it quits, see [The Ollama app](services.md#the-ollama-app).
- **`status -Json`** prints one line of JSON and nothing else.
- **`update`** brings a release install of the launcher to its latest release, and every part
  to its pin, after it shows the plan and you confirm. `-Tools` also upgrades the winget
  packages; `-Rollback` returns to the launcher version before.
- **`uninstall -RemoveData`** also deletes the data folders.

A switch that does not belong to the verb is an error.

One run at a time:

- `start` does not wait: while any other launcher run is active, it stops at once with exit
  code 1.
- `install`, `stop`, `update`, `uninstall` and `shortcuts` wait up to 300 s for another run to
  finish.
- `status` runs beside any of them.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Done. For `status`: everything the settings turn on runs and is healthy. |
| 1 | Failed. For `status`: Ollama or Open WebUI does not run or does not answer. |
| 2 | Done, with warnings. For `status`: degraded. |

By verb:

- `install`: 2 also when the file tools or images (Git, ComfyUI or the checkpoint) failed while
  chat works. 1 when Ollama, uv, the chat model or Open WebUI failed.
- `start`: 2 also with images or file tools off. 1 when Open WebUI did not come up.
- `stop`: 1 when something could not be stopped, such as an Ollama app the launcher started.
- `update`: 2 also when it could not check for a newer launcher, or when you declined the plan.
  1 also when a newer launcher failed a check, or could not stop everything to take over.
- `uninstall`: 0 also when you decline. 1 when something stays.
- Every verb returns 1 on an error.

`status` advice lines never change the exit code.

## Start menu shortcuts

`local-ai shortcuts` creates four shortcuts in
`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Local AI`:

- **Start Local AI** runs `local-ai.cmd start`.
- **Stop Local AI** runs `local-ai.cmd stop`.
- **Status Local AI** runs `local-ai.cmd status`.
- **Update Local AI** runs `local-ai.cmd update`. It shows the plan and asks before it changes
  anything.

They use the Ollama app's icon when it is installed. `install` creates no shortcuts.
`Shortcuts.Folder` sets another folder. `local-ai shortcuts -Remove` deletes the four
shortcuts, and the folder when it is then empty.

For a release install, the shortcuts run the release install's `local-ai.cmd`, so they keep
working after an update. For a git clone they point at the clone,
so run `local-ai shortcuts` again after you move it, or after a `git pull` that adds a shortcut.

`update` brings the shortcuts up to date, as `local-ai shortcuts` does, when both hold:

- it makes another launcher version active;
- the folder holds this install's **Start Local AI**.

So an install whose shortcuts an earlier version created gets **Update Local AI** with its next
update. When that fails, `update` warns and returns 2, and `local-ai shortcuts` tries again.
Shortcuts that point at a git clone or another folder stay as they are.

## What status checks

`status` reads only. It never starts the Ollama app. Its sections are:

- **Launcher**: the version that `VERSION` names, shown as `Launcher X.Y.Z`, and:
  - the repository and state folder;
  - another run in progress, settings that do not load, and packaged-app redirection;
  - whether the launcher is a release install, a git checkout or another folder.

  For a release install it also shows:
  - its folder and the version that `current` names;
  - whether every file of that version matches its manifest (degraded when not);
  - whether the version before is kept for a rollback;
  - the latest release that the last check found, with a line when a newer one is out and the
    date of a check older than 7 days. It reads that from `state.json` and never asks GitHub.

  `-Json` adds `launcher.kind`, `launcher.latest`, `launcher.checkedAt`,
  `launcher.updateAvailable` and `launcher.checkError`.
- **Ollama**:
  - the version, and whether the launcher started the Ollama app;
  - whether it listens beyond loopback;
  - the loaded models and their share of VRAM;
  - whether `local-chat` exists, and superseded aliases it still holds.
- **Services**: each service's process, port, version and pin.
  - An advice line names a running service that still uses older settings than `start` would
    give it now, with the command that fixes it.
  - Open WebUI is compared only while every other service runs.
  - A change `start` does not record, such as `ComfyUI.Args` or a new `files.key`, shows no line.
- **GPU and Ollama environment**: what `nvidia-smi` reports, and `OLLAMA_KV_CACHE_TYPE`.
- **File tools folder**: whether `start` would serve `Files.Root`, and why not.
- **Pins**: what `install-stamp.json` records against the pins. A difference names
  `local-ai update`; a missing part names `local-ai install`. A ComfyUI venv on the Microsoft
  Store Python counts as a difference.
- **Doctor checks**: the PowerShell version, Group Policy execution policies, launcher files
  that carry the download mark (`Zone.Identifier`), and the page file.
- **Logs**: the log files, the last error of the newest launcher run, and partial downloads
  left behind.

## Logs

The service logs are in `%LOCALAPPDATA%\local-ai\logs`: `open-webui.log`, `comfyui.log`,
`imagegate.log` and `files.log`, each with an `.err.log`. The launcher keeps 5 rotated copies
of each (`Logs.Keep`).

Each run also writes a transcript there; those of `status` and `uninstall` go to `%TEMP%`. The
newest 20 transcripts of each verb are kept, for at most 14 days. When a verb stops on an error,
it prints the path of its transcript.

## Where data lives

Nothing is written inside this repository, or inside the folder of a release version.

| Data | Location |
|---|---|
| A release install: `local-ai.cmd`, `current` and the versions in `versions` | `%LOCALAPPDATA%\Programs\local-ai-launcher` |
| Launcher settings, `state.json`, `install-stamp.json`, logs, backups, `files.key`, the files server | `%LOCALAPPDATA%\local-ai` |
| Open WebUI's database, uploads and secret key | `%LOCALAPPDATA%\open-webui` (`OpenWebUI.DataDir`) |
| Open WebUI and mcpo | uv's tool folder (`uv tool dir`) |
| Open WebUI's embedding model, downloaded at its first start | `%USERPROFILE%\.cache\huggingface` |
| ComfyUI, its `.venv` and the checkpoint | `%USERPROFILE%\ComfyUI` (`ComfyUI.Dir`) |
| The chat model | Ollama's store (`OLLAMA_MODELS`, else `%USERPROFILE%\.ollama\models`) |
| Start menu shortcuts | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Local AI` |
