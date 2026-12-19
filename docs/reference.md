# Commands and status

This page is the reference for the launcher's verbs and what they report:

- [Running it](#running-it), [Commands](#commands) and [Exit codes](#exit-codes);
- [Start menu shortcuts](#start-menu-shortcuts);
- [What status checks](#what-status-checks), [Logs](#logs) and [Where data lives](#where-data-lives).

## Running it

Where `local-ai` works, the README's [Use it](../README.md#use-it) says. It also works in
`cmd.exe` in the launcher's folder; elsewhere run `local-ai.cmd` by its path. `local-ai.cmd`
without a verb runs `start`.

The launcher's own messages write commands as `local-ai`. Write `local-ai` without quotes, and
in a folder you do not trust run it from PowerShell;
[Launcher updates](../SECURITY.md#launcher-updates) in SECURITY.md explains both.

`local-ai.cmd` sets the execution policy `RemoteSigned` for its own run only, so the PC's policy
stays as it is. The window pauses, so that a window a shortcut opened stays readable:

- after `status` and after `update`;
- after any exit code other than 0;
- after a `start` that reports a newer launcher, in the cases
  [The check at start](updates.md#the-check-at-start) gives.

With `-Json` it never pauses.

## Commands

The README's [verbs table](../README.md#use-it) lists the verbs. More on each:

- **`install`** never changes an installed Open WebUI version; that is `update`'s job.
- **`start`** runs `install` first when Ollama, the chat model or Open WebUI is not installed
  yet. A missing image or file part only turns that part off, with a warning. It prints the web
  address and the endpoint for coding tools. [What it runs](services.md#what-it-runs) lists the
  services.
- **`stop`**: which Ollama app it quits, see [The Ollama app](services.md#the-ollama-app).
- **`status`**: see [What status checks](#what-status-checks). With `-Json` it prints one line of
  JSON and nothing else.
- **`update`**: see [Updates](updates.md); `-Tools` is in [The parts](updates.md#the-parts),
  `-Rollback` in [Rollback](updates.md#rollback).
- **`uninstall`**: see [Uninstall](updates.md#uninstall), which also says what `-RemoveData`
  deletes.
- **`shortcuts`**: see [Start menu shortcuts](#start-menu-shortcuts).

A switch that does not belong to the verb is an error.

One run at a time:

- `start` does not wait: while any other launcher run is active, it stops at once with exit
  code 1, on Linux within about a second.
- `install`, `stop`, `update`, `uninstall` and `shortcuts` wait up to 300 s for another run to
  finish.
- `status` runs beside any of them.

On Linux the lock is a file, so it holds across terminal windows;
[Where data lives](#where-data-lives) names it. The system releases the lock when a run ends,
also after a crash.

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

**On Linux** the four are menu entries in `~/.local/share/applications/local-ai`, which follows
`XDG_DATA_HOME`: `local-ai-start.desktop`, `local-ai-stop.desktop`, `local-ai-status.desktop` and
`local-ai-update.desktop`. Desktop menus list them by the same names as on Windows.

- Each runs `local-ai` with its verb in a terminal, chosen as for the Windows shortcuts above: for
  a release install the shim in the install folder.
- The terminal waits for Enter after `status`, after `update` and after any exit code other
  than 0.
- Each entry records the `local-ai` it runs in `X-LocalAI-Target`, which `update` reads to find
  this install's entries.
- `-Remove`, `update` and `uninstall` handle them as on Windows.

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
  Store Python shows a line that says how to replace it.
- **Doctor checks**: the PowerShell version, Group Policy execution policies, launcher files
  that carry the download mark (`Zone.Identifier`), and the page file. On Linux in place of the
  last three:
  - the `local-ai` that runs by its name, and where its link leads;
  - whether `systemd-inhibit` can keep the PC awake during `install` and `update`;
  - memory, swap and the kernel's overcommit mode, with advice when `vm.overcommit_memory` is 2
    and a commit limit below 20 GB leaves too little for `Images.UnloadChat`.
- **Logs**: the log files, the last error of the newest launcher run, and partial downloads
  left behind.

## Logs

The service logs are in `%LOCALAPPDATA%\local-ai\logs`, on Linux in
`~/.local/share/local-ai/logs` (below `XDG_DATA_HOME` when that is a full path): `open-webui.log`,
`comfyui.log`, `imagegate.log` and `files.log`, each with an `.err.log`. On Linux there is also
`ollama.log`, with `ollama.err.log`, of the `ollama serve` that the launcher runs. The launcher keeps 5
rotated copies of each (`Logs.Keep`).

Each run also writes a transcript there; those of `status` and `uninstall` go to `%TEMP%`, on
Linux to the temp folder (`TMPDIR`, else `/tmp`). The newest 20 transcripts of each verb are
kept, for at most 14 days. When a verb stops on an error,
it prints the path of its transcript.

## Where data lives

Nothing is written inside this repository, or inside the folder of a release version.

| Data | Location |
|---|---|
| A release install: `local-ai.cmd`, `current` and the versions in `versions` | `%LOCALAPPDATA%\Programs\local-ai-launcher`, on Linux `~/.local/share/local-ai-launcher` with the shim `local-ai` |
| On Windows, the launcher's settings, `state.json`, `install-stamp.json`, logs (see [Logs](#logs)), `files.key`, the files server | `%LOCALAPPDATA%\local-ai` |
| On Linux, the launcher's settings `settings.psd1` and `local-chat.Modelfile` | `~/.config/local-ai` |
| On Linux, `state.json`, `install-stamp.json`, logs (see [Logs](#logs)), `files.key`, the files server | `~/.local/share/local-ai` |
| Open WebUI's backups | `%LOCALAPPDATA%\local-ai\backups`, on Linux `~/.local/share/local-ai/backups` |
| On Linux, the uv, Ollama and Node.js that `install` downloads | `~/.local/share/local-ai/tools` |
| Open WebUI's database, uploads and secret key | `%LOCALAPPDATA%\open-webui` (`OpenWebUI.DataDir`), on Linux `~/.local/share/open-webui` |
| Open WebUI and mcpo | uv's tool folder (`uv tool dir`), on Linux `~/.local/share/uv` and `~/.local/bin` |
| Open WebUI's embedding model, downloaded at its first start | `%USERPROFILE%\.cache\huggingface`, on Linux `~/.cache/huggingface` |
| ComfyUI, its `.venv` and the checkpoint | `%USERPROFILE%\ComfyUI` (`ComfyUI.Dir`), on Linux `~/ComfyUI` |
| The chat model | Ollama's store (`OLLAMA_MODELS`, else `%USERPROFILE%\.ollama\models`, on Linux `~/.ollama/models`) |
| On Linux, the lock that keeps runs apart | `local-ai-launcher-<hash>.lock` in the runtime folder `$XDG_RUNTIME_DIR`, where the file stays until you log out; without a runtime folder of your own, `~/.local/share/local-ai/launcher.lock`, which stays |
| Start menu shortcuts | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Local AI`, on Linux the menu entries in `~/.local/share/applications/local-ai` |

On Linux, the launcher's own folders follow the XDG variables when one holds a full path:
`~/.config/local-ai` moves below `XDG_CONFIG_HOME`, and its folders in `~/.local/share` move
below `XDG_DATA_HOME`. These are its release install and its data folder, with `tools`, `backups`
and the fallback lock. Open WebUI's data and the menu entries follow too, while
`OpenWebUI.DataDir` and the shortcuts folder keep their defaults.

On Linux the launcher creates its data folder and the `backups` folder in it for your user alone
(mode 0700). They hold `files.key` and the backups that [Secrets](../SECURITY.md#secrets) calls
secret. Folders made by 1.3.0 keep the mode they have; make them private with
`chmod 700 ~/.local/share/local-ai ~/.local/share/local-ai/backups`.
