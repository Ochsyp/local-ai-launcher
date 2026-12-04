# local-ai-launcher

[![CI](https://github.com/Ochsyp/local-ai-launcher/actions/workflows/ci.yml/badge.svg)](https://github.com/Ochsyp/local-ai-launcher/actions/workflows/ci.yml)

A launcher for a local AI stack on one Windows PC:

- **Ollama** serves the chat model `local-chat`.
- **Open WebUI** is the chat front end.
- **ComfyUI** draws images.
- An **image gate** frees the GPU for each image.
- Optional **file tools** let the model read one folder.

`local-ai.cmd` installs, starts, stops, checks, updates and removes the stack.

## Who it is for

One person on a single-user Windows 10 or 11 PC they trust, with an NVIDIA GPU, who wants chat and
images that stay on that PC. The stack is not for sharing over a network.
[Requirements](#requirements) lists what the PC needs.

## What it runs

| Service | Address | Runs when |
|---|---|---|
| Ollama | `http://127.0.0.1:11434` | always |
| Open WebUI 0.12.4 | `http://127.0.0.1:8080` | always |
| ComfyUI v0.42.5 | `http://127.0.0.1:8188` | with `Images.Enabled` |
| Image gate (`src\image_gate.py`) | `http://127.0.0.1:8190` | see [The image gate](#the-image-gate) |
| File tools (mcpo and the files server) | `http://127.0.0.1:8189` | with `Files.Root` |

Ollama is the exception to the loopback addresses: the Ollama app chooses its own bind address,
and the launcher never sets `OLLAMA_HOST`. `install`, `start` and `status` warn when Ollama
listens beyond loopback. If that happens, turn off *Expose Ollama to the network* in the Ollama
app's settings, make sure `OLLAMA_HOST` is unset or names `127.0.0.1`, then quit and restart the
app.

The launcher never runs `ollama serve`. When Ollama does not answer, `install`, `start`,
`update` and `uninstall` start the Ollama app hidden, as the `ollama` program does:
`ollama app.exe --hide --fast-startup` from the folder of `ollama.exe`. When the app is not
there, they run `ollama list` instead. They start nothing and only wait in these cases:

- while Ollama's installer runs;
- when `Ollama.Url` names another computer;
- while another program holds its port.

The launcher records in `state.json` an Ollama app that it started, and `local-ai stop` quits
that app again. This includes the app Ollama's installer starts when `install` installs Ollama,
and the one it starts again when `update -Tools` upgrades an app the launcher started.

`stop` leaves these Ollama apps running:

- An Ollama that already ran.
- An app started through `ollama list`, or one the launcher cannot tell apart from another app.
  The launcher does not record such an app, and says so.
- An app the launcher started, while another program has a model loaded in it or is still
  connected to it, such as a coding tool on the `/v1` endpoint, while the Ollama window is open,
  or while it runs in another Windows session, whose windows `stop` cannot see. `stop` then says
  so.

To point `Ollama.Url` at another server, set `OLLAMA_HOST` to the same server too, since the
`ollama` program reads only that (see [Settings](#settings)). Then run `local-ai stop` in a new
window before `start` or `update`. Until then `status` names the app
the launcher recorded for the old server, and `stop` quits it. When `start` runs, also the start
that `update` runs for its check, the launcher forgets that app. The app then keeps running until
you quit it from its tray icon.

## Requirements

- Windows 10 or 11 with `winget`.
- Windows PowerShell 5.1: `local-ai.cmd` runs `powershell.exe`, not PowerShell 7.
- An NVIDIA GPU for images, with a driver for the CUDA 13.0 builds of PyTorch that ComfyUI
  gets. Chat uses the GPU too. The settings are tuned for an NVIDIA GPU with a mid-range amount of
  VRAM. `local-chat` reads images, so it needs about 2 GB of VRAM beyond the text model.
- Free disk space. `install` checks each part first and wants its size plus 10 percent: the
  chat model about 8.3 GB, Open WebUI about 3 GB, ComfyUI's environment about 4.6 GB and the
  image checkpoint about 6.9 GB.
- An internet connection for `install` and `update`.

`install` gets these with `winget` when they are missing:

| Package | When | Scope |
|---|---|---|
| Ollama (`Ollama.Ollama`) | always | user |
| uv (`astral-sh.uv`) | always | user |
| Git (`Git.Git`) | with `Images.Enabled` | user |
| Node.js LTS (`OpenJS.NodeJS.LTS`) | only for the file tools | machine; Windows asks for administrator approval |

uv then installs Open WebUI and mcpo as uv tools, and the Pythons they need.

Git comes last, at the image step, after the chat model, Open WebUI and the file tools. When its
install fails,
chat still works: `install` warns that images are not set up.

## Quick start

1. Install the launcher from a release, as [Install from a release](#install-from-a-release)
   describes, or clone the repository, as [Install from a git clone](#install-from-a-git-clone)
   describes.
2. Open a console window or Windows Terminal. Do not use a terminal inside a packaged app; see
   [Where to run it](#where-to-run-it).
3. Run `local-ai install`. The first install downloads several GB.
4. Run `local-ai start`. The browser opens Open WebUI at `http://127.0.0.1:8080`.
5. Create your account. On a fresh data folder the first account becomes the admin; see
   [Signing in](#signing-in).
6. Optionally run `local-ai shortcuts`; see [Start menu shortcuts](#start-menu-shortcuts).

`local-ai` works in any window once the launcher's folder is on your Path (see
[Install from a release](#install-from-a-release)), and in `cmd.exe` in the launcher's folder.
Elsewhere run `local-ai.cmd` by its path. `local-ai.cmd` without a verb runs `start`. The
launcher's own messages write commands as `local-ai`. Write `local-ai` without quotes, and in
a folder you do not trust run it from PowerShell; [Launcher updates](SECURITY.md#launcher-updates)
in SECURITY.md explains both.

`local-ai.cmd` sets the execution policy `RemoteSigned` for its own run only, so the PC's policy
stays as it is. The window pauses after `status`, after `update`, after any exit code other than 0,
and after a `start` that reports a newer launcher in the cases [The launcher](#the-launcher) gives,
so a window that a shortcut opened stays readable. With `-Json` it never pauses.

### Install from a release

1. On the [Releases page](https://github.com/Ochsyp/local-ai-launcher/releases), download
   `install.ps1` and `SHA256SUMS` of the newest release into one folder.
2. Check `install.ps1`: its SHA-256 must match its line in `SHA256SUMS`.

   ```powershell
   (Get-FileHash -Algorithm SHA256 .\install.ps1).Hash.ToLowerInvariant()
   Get-Content .\SHA256SUMS
   ```

   With the GitHub CLI, `gh release verify-asset vX.Y.Z install.ps1 --repo
   Ochsyp/local-ai-launcher` also checks that the file belongs to that published release.
3. Open a console window or Windows Terminal in that folder, unblock the file and run it:

   ```powershell
   Unblock-File .\install.ps1
   powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\install.ps1 -AddToPath
   ```

4. Open a new console window, then go on with `local-ai install`. On a PC where the launcher
   ran before, as from a git clone, the parts are installed already: `install.ps1` then names
   `local-ai status` instead, which says whether `local-ai update` should bring them to the new
   version's pins.

`install.ps1` asks GitHub for the latest release and downloads its zip. It checks the zip's
SHA-256 against the digest GitHub lists and every file against the manifest in the zip, then puts
the release into `versions\vX.Y.Z`. That version's own module then writes `local-ai.cmd` and the
file `current`, which names the active version. `install.ps1` reads no settings, so
`Launcher.RequireImmutable` does not apply to it. Its options:

- `-Tag vX.Y.Z` installs that release instead of the latest one.
- `-AddToPath` adds the launcher's folder to your user Path, so that `local-ai` works in the
  windows you open from then on.
- `-Shortcuts` runs `local-ai shortcuts`.

It refuses a draft, a prerelease, a release that is not immutable and any failed check, and then
changes nothing. It also refuses while another version is installed and whole,
because `local-ai update` moves between versions. To set up the active version anew, for example
after `local-ai.cmd` was deleted, run it again with `-Tag` and that version.

`install.ps1` also runs straight from the release, in one line:

```powershell
irm https://github.com/Ochsyp/local-ai-launcher/releases/download/v1.2.1/install.ps1 | iex
```

To pass options, make a script block of it:

```powershell
& ([scriptblock]::Create((irm https://github.com/Ochsyp/local-ai-launcher/releases/download/v1.2.1/install.ps1))) -AddToPath -Shortcuts
```

The address names one release, so it always gets the same `install.ps1`. The script still
installs the latest release unless you pass `-Tag`.

**Warning:** the one-liner runs the script as soon as it arrives, before you or anything else can
check it. It trusts GitHub and the HTTPS connection alone. The steps above check the file first.

### Install from a git clone

For contributors.

1. Clone the repository. If you downloaded it as a ZIP file, unblock the files first, since
   Windows refuses to run downloaded scripts:

   ```powershell
   Get-ChildItem -LiteralPath 'C:\path\to\local-ai-launcher' -Recurse -File | Unblock-File
   ```

2. Open a console window or Windows Terminal in the repository folder, and run
   `.\local-ai.cmd install` there. To update the launcher's code, run `git pull` on `main`.

## Where to run it

Run `local-ai.cmd` from a console window, Windows Terminal or the Start menu shortcuts.

Launcher 1.1.0 and older fail when run from PowerShell 7, with "The term 'Get-FileHash' is not
recognized": their `local-ai.cmd` hands PowerShell 7's module path to Windows PowerShell, which
then cannot load its own commands. Later versions clear that path. For an older version, clear it
for that one command, as in `cmd /d /c "set PSModulePath=& local-ai update"`, or run it from
Windows PowerShell or the Start menu shortcuts. Run `install.ps1` of 1.1.0 and older from Windows
PowerShell too.

Do not run it from a terminal built into a packaged app, one that Windows runs in the app's own
container. Windows puts the folders that such an app's processes create in `%LOCALAPPDATA%` and
`%APPDATA%` into the package's private store. Other windows never see them there. The launcher
detects this: every verb but `status` then refuses to run, with exit code 1, and changes nothing,
and `status` reports it. `install.ps1` refuses as well.

A private copy of `%LOCALAPPDATA%\local-ai` below `%LOCALAPPDATA%\Packages` also blocks every
verb but `status`. Check whether the copy holds logs or state that the real folder lacks, then
move it out of `%LOCALAPPDATA%\Packages`.

## Commands

| Command | What it does |
|---|---|
| `local-ai install` | Installs what is missing, as the settings ask. It never changes an installed Open WebUI version; that is `update`'s job. |
| `local-ai start [-NoBrowser]` | Starts the services of [What it runs](#what-it-runs). Runs `install` first when Ollama, the chat model or Open WebUI is not installed yet; a missing image or file part only turns that part off, with a warning. Opens the browser unless `-NoBrowser` is given, and prints the web address and the endpoint for coding tools. |
| `local-ai stop` | Stops what `start` started and unloads `local-chat`. Which Ollama app it quits: see [What it runs](#what-it-runs). |
| `local-ai status [-Json]` | Reports what runs and what needs attention; see [What status checks](#what-status-checks). `-Json` prints one line of JSON and nothing else. |
| `local-ai update [-Tools] [-Rollback]` | Brings a release install of the launcher to its latest release, and every part to its pin, after it shows the plan and you confirm. `-Tools` also upgrades the winget packages; `-Rollback` returns to the launcher version before. See [Updates and backups](#updates-and-backups). |
| `local-ai uninstall [-RemoveData]` | Removes what `install` set up, after you confirm. `-RemoveData` also deletes the data folders. See [Uninstall](#uninstall). |
| `local-ai shortcuts [-Remove]` | Creates or removes the Start menu shortcuts; see [Start menu shortcuts](#start-menu-shortcuts). |

A switch that does not belong to the verb is an error.

`start` does not wait: while any other launcher
run is active, it stops at once with exit code 1. `install`, `stop`, `update`, `uninstall` and
`shortcuts` wait up to 300 s for another run to finish. `status` runs beside any of them.

### Exit codes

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

`update` brings the shortcuts up to date, as `local-ai shortcuts` does, when it makes another
launcher version active and the folder holds this install's **Start Local AI**. So an install whose
shortcuts an earlier version created gets **Update Local AI** with its next update. When that fails,
`update` warns and returns 2, and `local-ai shortcuts` tries again. Shortcuts that point at a git
clone or another folder stay as they are.

## Settings

`config\defaults.psd1` holds every default and every version pin. To change a setting, put
the same keys in `%LOCALAPPDATA%\local-ai\settings.psd1`. Do not edit the tracked file.

- Tables merge key by key. Single values and lists replace the default.
- An unknown key, a value of the wrong kind or a `settings.psd1` that does not load is an
  error. Then only `stop`, `status` and
  `uninstall` run until you fix it.
- `%VAR%` expands in every string. Paths that start with `config\` are relative to the
  repository.

An example `settings.psd1`:

```powershell
@{
    Files     = @{ Root = 'C:\AI-Files' }
    Images    = @{ UnloadChat = $true }
    OpenWebUI = @{ Env = @{ RAG_EMBEDDING_MODEL_AUTO_UPDATE = 'False' } }
}
```

Common keys:

| Key | Default | Purpose |
|---|---|---|
| `Model.Alias` | `'local-chat'` | The model name Open WebUI and coding tools use. It stays when the weights change. |
| `Model.Modelfile` | `'config\local-chat.Modelfile'` | Context length (32768), template and sampling. A copy at `%LOCALAPPDATA%\local-ai\local-chat.Modelfile` replaces it. |
| `Model.SupersededAliases` | `@()` | Aliases of earlier chat models. `status` lists those Ollama still holds, and `update` offers to remove each one. Never `Model.Alias` or `Model.Source`. |
| `Ports.OpenWebUI`, `.ComfyUI`, `.Files`, `.ImageGate` | 8080, 8188, 8189, 8190 | Loopback ports, each from 1024 to 65535 and distinct. |
| `Ollama.Url` | `''` | Empty: `OLLAMA_HOST`, else `http://127.0.0.1:11434`, the `ollama` program's default. A set value must name the server the `ollama` program uses, which follows only `OLLAMA_HOST` in the launcher's window, or that default when it is unset; otherwise `install`, `start` and `update` stop with exit code 1. |
| `Images.Enabled` | `$true` | `$false` skips ComfyUI and turns Open WebUI's image button off; see [Images](#images). |
| `Images.UnloadChat` | `$true` | Send images through the image gate, which unloads `local-chat` first; see [The image gate](#the-image-gate). |
| `Files.Root` | `''` | The folder for the file tools; empty turns them off. See [File tools](#file-tools). |
| `OpenWebUI.Env` | a table | Open WebUI's environment for every start; see below. |
| `OpenWebUI.InheritEnvironment` | `@()` | More variable names that Open WebUI inherits from the window that runs `start`, such as `HTTPS_PROXY`; see [Environment of the other services](SECURITY.md#environment-of-the-other-services). |
| `OpenWebUI.DataDir` | `'%LOCALAPPDATA%\open-webui'` | Open WebUI's data folder. |
| `OpenWebUI.ExcludeNewer`, `HfCli.ExcludeNewer` | a UTC time | Open WebUI's and the `hf` CLI's dependencies install as they stood at this time, as mcpo's and ComfyUI's do. uv then finds no release newer than this time, the pinned one included, so when you raise `OpenWebUI.Version` or `HfCli.Version`, move this time past that release too, or empty it to lift the limit. A change makes `update` reinstall Open WebUI, after a backup. |
| `ComfyUI.Dir` | `'%USERPROFILE%\ComfyUI'` | The ComfyUI checkout, at most 133 characters. |
| `ComfyUI.InheritEnvironment` | `@()` | More variable names that ComfyUI, not the image gate, inherits from the window that runs `start`; see [Environment of the other services](SECURITY.md#environment-of-the-other-services). |
| `Update.KeepBackups` | 3 | How many of its own Open WebUI backups `update` keeps; see [The parts](#the-parts). |
| `Launcher.CheckForUpdates` | `$true` | For a release install, `start` checks for a newer launcher release; see [The launcher](#the-launcher). |
| `Launcher.KeepVersions` | 2 | How many launcher versions `update` keeps, from 2 to 5; 2 keeps three, since it never deletes the new, the active or the previous one. See [The launcher](#the-launcher). |
| `Launcher.RequireImmutable` | `$true` | Install only immutable releases, whose files and tag cannot change; see [The launcher](#the-launcher). |
| `Launcher.Repo` | `'Ochsyp/local-ai-launcher'` | The GitHub repository whose releases `update` installs. Another one runs whatever its owner publishes; see [Launcher updates](SECURITY.md#launcher-updates). |

`OpenWebUI.Env` accepts any key, and an empty value removes the variable, except `NO_PROXY` and
`DEFAULT_MODEL_METADATA`, which the launcher merges with its own values. Open WebUI runs with
`ENABLE_PERSISTENT_CONFIG` set to `False`, so `OpenWebUI.Env` wins over the database: a change
in *Admin Settings* reverts at the next start, and a lasting setting goes in `OpenWebUI.Env`. The
launcher sets some variables itself, such as `DATA_DIR`, `OLLAMA_BASE_URL`,
the image keys and `TOOL_SERVER_CONNECTIONS`. It ignores those in `OpenWebUI.Env` with a warning.

Open WebUI reads its environment only when it starts, so run `stop` and then `start` after a
change. A setting in your Windows user variables reaches Open WebUI only through `OpenWebUI.Env`,
or through `OpenWebUI.InheritEnvironment`, which passes the window's value on;
[Environment of the other services](SECURITY.md#environment-of-the-other-services) shows it for a
proxy.

## Signing in

Open WebUI runs with `WEBUI_AUTH` set to `True` and `ENABLE_SIGNUP` set to `False`. On a fresh
data folder, Open WebUI 0.12.4 still lets the first account sign up, and that account becomes
the admin. After that, sign-up is closed. A data folder that already holds accounts keeps them.
For Open WebUI's other safety settings, see [Open WebUI](SECURITY.md#open-webui).

## Images

With `Images.Enabled`, `install` clones ComfyUI into `ComfyUI.Dir` with its own uv environment,
on a uv-managed Python 3.13, and the CUDA build of PyTorch. It downloads the
SDXL checkpoint `DreamShaperXL_Lightning.safetensors` at a pinned revision and checks its
SHA-256. Open WebUI's image button then renders 1024x1024 images in 6 steps through ComfyUI.

- ComfyUI runs with its core nodes only and with `--offline`. For the flags the launcher drops,
  see [Network](SECURITY.md#network) in SECURITY.md.
- The image gate runs on ComfyUI's `.venv` too.
- `install` keeps a `.venv` that it finds in place, such as one the earlier scripts made. Such
  a venv may run on the Microsoft Store Python, whose launches can fail or hang until Windows
  restarts. ComfyUI and the image gate then fail with it. `status` and `start` warn about such a
  venv, and `local-ai update` makes it anew (see [The parts](#the-parts)).
- Images are on only for a `start` that launches ComfyUI. Otherwise the image button is off.
- Image editing is off, because no editing workflow is set up.
- The workflow ends in a preview node, which ComfyUI keeps only in its temp folder until its
  next start.

### The image gate

An image is slow while `local-chat` holds the GPU's memory. When ComfyUI runs, with
`Images.UnloadChat` and Ollama on a loopback address, Open WebUI sends images to the image gate
instead of to ComfyUI. With `Images.UnloadChat = $false`, or with Ollama beyond loopback, Open
WebUI talks to ComfyUI directly and no gate runs. Before each image, the gate unloads
`local-chat` from Ollama and waits until Ollama no longer lists it. Then it forwards the image to
ComfyUI.

- On the test GPU: about 8 s per image instead of 32 to 38 s.
- The next chat or coding-tool request reloads `local-chat`, which takes 7 to 10 s.
- The gate waits at most `Images.UnloadTimeoutSeconds` (30 s), an answer still streaming
  included. On an Ollama error or a timeout it logs a warning and forwards the image anyway.
- It unloads only `Model.Alias`, so another model stays in VRAM while an image renders.
- It refuses requests from web pages: a foreign `Origin`, a cross-site fetch or a foreign
  `Host`.
- Its log holds one line per event, never prompt text.

### Page file

Each reload of `local-chat` after an image commits about 11 GB of virtual memory. On a PC
with little RAM and a system-managed page file that Windows has shrunk, a reload can fail
with `CUDA error: shared object initialization failed`.

Set a fixed page file of about 20 GB or more under *System Properties > Advanced > Performance
Settings > Advanced > Virtual memory > Change*. That should avoid the error; it is not measured yet.
The launcher never changes the page file.
`status` gives this advice while images unload chat and the page file is system-managed or
smaller than 20 GB.

## File tools

To turn the file tools on:

1. Create a dedicated folder that only you write to and that holds nothing secret. A short
   path such as `C:\AI-Files` works best.
2. Set `Files.Root` to it in `settings.psd1`.
3. Run `local-ai install`. It installs Node.js, mcpo 0.0.20 and
   `@modelcontextprotocol/server-filesystem` 2.3.0 from the lockfile in `config\files-server`,
   and creates the key file.
4. Run `local-ai start`.

Open WebUI offers them as **Workspace files**: `read_text_file`, `list_directory`,
`search_files`, `get_file_info` and `list_allowed_directories`. Only the admin account gets the
tools.

The tools are read-only. The launcher starts the files server with `--read-only`, so it offers
only the tools the server marks read-only, also in a later release. mcpo also hides every write
tool, `append_file` and `copy_file` among them. The settings check refuses a
`Files.DisabledTools` that leaves one out.

The settings check already refuses a `Files.Root` that is not a full path on a drive letter. Each
`start` checks the folder first. It leaves the file tools off, with a warning, when `Files.Root`:

- is a drive root, or is not an existing folder;
- is `%USERPROFILE%` or a folder above it;
- is a link (a junction or symbolic link), or has one on its path;
- has a name on its path that the files server refuses: a Windows device name, such as `aux` or
  `con.txt`, or a name ending in a dot or a space;
- lies in or around `%LOCALAPPDATA%\local-ai`, this repository, uv's tool folder,
  `OpenWebUI.DataDir` or `ComfyUI.Dir`;
- holds a file or folder whose name matches `Files.DenyPatterns`, such as `.env`, `*.key`,
  `*secret*`, `.git` or `.ssh`;
- holds a hard link to a file that also has a name outside it, as a `.venv` that uv made does;
- holds a folder this account cannot list, a file it cannot open to count its names, or more
  than 100000 entries.

The check does not follow links inside the folder; the files server refuses those that lead outside
it. Files added while mcpo runs are not checked. `status` shows the result under **File tools
folder** (see [What status checks](#what-status-checks)).

`start` restarts a running mcpo, and says so, when its settings changed, such as `Files.Root`,
or when `install` replaced the files server. The change then applies in that start. A file-tool
call running at that moment fails; ask again.

Open WebUI keeps running through that restart and still holds the old address or key; after a
new `Ports.Files` or `files.key`, run `local-ai stop`, then `local-ai start`.

Know these limits:

- The model may quote any file in the folder.
- On Windows the files server refuses a path that names an NTFS alternate data stream, such as
  `file.txt:Zone.Identifier`, or that has a part which is a device name, such as `NUL` or
  `aux.txt`, or ends in a dot or a space. `list_directory` still shows such names, and
  `search_files` skips them without a word.
- It cannot read a file in a folder whose path is longer than 258 characters, since Windows does
  not let it enter such a folder. `list_directory` and `search_files` still show the file.
- `read_text_file` returns a whole file unless the model asks for its head or tail. A text file
  of about 300 KB overflows `local-chat`'s context and leaves the answer unusable.
- `search_files` stops with an error once it has visited more entries than the check of `start`
  allows, as in a folder that grew since. It also stops when one folder takes more than
  15 s to answer. A narrower path or exclude patterns get past that. After its results it names
  the folders it could not read. A plain name among its exclude patterns, such as `node_modules`,
  leaves out that folder at any depth.
- The mcpo API key lives in `files.key` (see [Where data lives](#where-data-lives)), which only
  your account may open. mcpo 0.0.20 takes the key only on its command line, so other programs
  that run as the same user can read it there, as they can in Open WebUI's
  `TOOL_SERVER_CONNECTIONS`. Open WebUI gets `NO_PROXY` with `127.0.0.1`, `localhost` and `::1`
  added, so no proxy sees the key or the files the tools read.

## The model list and tools in chats

Open WebUI lists only `local-chat`, because the launcher sets `OLLAMA_API_CONFIGS` to that
model. Your other Ollama models stay hidden there. To list them all, set
`OpenWebUI.Env.OLLAMA_API_CONFIGS = ''`.

With the file tools on, every new chat starts with **Workspace files** selected. A model saved
in *Workspace > Models* keeps the tools it was saved with instead, so turn on **Workspace
files** there. To change Open WebUI's built-in tools for every model, set
`OpenWebUI.Env.DEFAULT_MODEL_METADATA`, for example to `'{"builtinTools":{"notes":false}}'`.

## Using local-chat from coding tools

Ollama serves an OpenAI-compatible API at `http://127.0.0.1:11434/v1`. Use the model name
`local-chat`. Ollama answers one request at a time, so a coding tool and a chat wait for each
other.

To point Qwen Code at it:

```text
ollama launch qwen --model local-chat --config --yes
```

## Updates and backups

### The launcher

For a release install, `local-ai update` first asks GitHub for the latest release of
`Launcher.Repo`, and waits at most 15 s. It takes only a release tagged `vX.Y.Z` that is no draft
or prerelease and, while `Launcher.RequireImmutable` is on, is immutable. When that
release is newer than the version that runs, `update`:

1. downloads its zip into `staging`;
2. checks the zip's SHA-256 against the digest GitHub lists, and every file against the
   manifest, which must name the commit of the tag;
3. moves the release into `versions\vX.Y.Z`. Up to here it asks no question and changes
   nothing that runs.
4. hands over to the new version, whose `update` shows the plan and asks once. The plan starts
   with `Launcher: vOLD -> vNEW (<repository>, sha256:<digest>)`, then lists the parts against
   the new version's pins.

On yes, it stops what runs, points `current` at the new version, brings the Start menu shortcuts
up to date when there are any (see [Start menu shortcuts](#start-menu-shortcuts)), then updates
the parts. When
only the launcher changes, it points `current` at once, and what runs keeps running until the
next start.

On no, nothing changes, and the new version waits in `versions` for the next run. When not
everything can be stopped, nothing changes either. [Exit codes](#exit-codes) gives the codes.

- `update` says when the launcher is at the latest release, and never installs an older one.
- When the release or its zip fails a check, `update` stops with `Update changed nothing`, and
  updates no part either.
- Without network, or when GitHub does not answer or limits the requests, it warns that it could
  not check, keeps the launcher as it is, and goes on with the parts.
- Once the new version is in `versions`, `update` deletes the oldest others beyond
  `Launcher.KeepVersions`. It never deletes the new version, the active one, the one before
  it or the one that runs, so the default of 2 keeps three.

`local-ai update -Rollback` goes back to the version before, which `status` names. That version
must still be in `versions` and match its manifest. It downloads no launcher. It shows the plan,
warns, and asks you to type `rollback`. Then it runs that version's `update`, which checks the
parts as every `update` does: Ollama must answer, and a ComfyUI that goes back to another tag
needs the network for that check. Its plan starts with `Launcher: vNEW -> vOLD` and asks once.
Only its yes points `current` back and brings the parts back to that version's pins.

The launcher stays as it is, and `update -Rollback` can run again, in these cases:

- you answer no;
- that version does not accept your `settings.psd1`;
- a part cannot be checked;
- not everything can be stopped.

After a rollback, Open WebUI may meet data that the newer version has already migrated. Its
backups (see [The parts](#the-parts)) are the fallback.

For a release install, `start` checks for a newer release too, at most once per
`Launcher.CheckIntervalHours` (24, from 1 to 168) and for at most 5 s. When one is out, the start
that checked prints one line that names `local-ai update` and the Start menu shortcut **Update
Local AI**; later starts in that interval print nothing. The check installs nothing and never
changes the exit code.
`Launcher.CheckForUpdates = $false` turns that check off.

When `start` printed the line and ends with exit code 0, it waits for a key before it returns.
It waits only in a console window that
reads the keyboard and shows the output. It never waits when its input or output is redirected,
as when a program runs it or reads what it prints. Nor does it wait when the `powershell.exe` that
runs `src\local-ai.ps1` has `-NonInteractive`, but `local-ai.cmd` starts its PowerShell without
it. So a scheduled task that runs `local-ai start` where nobody can press a key should redirect
its input, as `cmd /c "local-ai start < NUL"` does.

A git checkout never updates its own code: `update` says so and goes on with the parts. Update it
with git, as [Install from a git clone](#install-from-a-git-clone) says, or install a release. A
release zip that you extracted by hand does not update itself either; `install.ps1` sets up a
release install that does.

### The parts

`local-ai update` compares what is installed with the pins in the [Settings](#settings). When
something differs and you answer yes to its plan, it:

1. stops the stack, but not Ollama, which it still needs;
2. backs up Open WebUI's data to `%LOCALAPPDATA%\local-ai\backups` before it changes Open
   WebUI: `webui.db` with its `-wal` and `-shm` files, `.webui_secret_key`, `uploads`,
   `vector_db` and the old package versions;
3. updates Open WebUI, ComfyUI (moved to its tag), the file tools, the model and the
   checkpoint, as needed, and with
   `-Tools` also the winget packages of [Requirements](#requirements);
4. starts the stack and checks each service;
5. rolls Open WebUI back when the new version fails the check: it reinstalls the old version
   with its saved package versions and restores the data from the backup;
6. when the update did not fail, offers to remove each superseded alias that Ollama still
   holds, with its own question;
7. leaves the stack running only when it ran before.

When everything already matches its pin, `update` changes nothing else but still makes that
offer.

An Ollama that answered when `update` began keeps running. When Ollama did not answer then,
`update` quits the Ollama app it started when it ends, also when it ends early, unless the stack
runs then.

`update` makes ComfyUI's `.venv` anew when it runs on the Microsoft Store Python. It moves it
aside to `<ComfyUI.Dir>.local-ai-old-venv`, creates a new one on a uv-managed Python and installs
the same pinned packages into it. uv takes them from its cache where it holds them, so PyTorch is
not downloaded again. `update` deletes the old venv once the new one passes the torch check, and
moves it back when it does not.
Models, input, output, user and custom_nodes stay; packages that you added to the venv by hand
are not carried over.

A rollback moves the data the new version used to `backups\open-webui-failed-<time>`, which
nothing deletes. `update` keeps the newest `Update.KeepBackups` of its own backups, and
deletes older ones only after the new version passed the check. The backup that `install`
makes of an existing `webui.db` stays as well.

Ollama's installer stops the Ollama app and any loaded model, so `update -Tools` upgrades
Ollama last. `-Tools` upgrades Node.js only when `install` put it in. Run `local-ai install`
first when `install-stamp.json` records no install yet.

## Uninstall

`local-ai uninstall` lists what it removes and asks once; the default answer is No. Then it
stops the stack and removes:

- the Start menu shortcuts;
- the uv tools `open-webui` and `mcpo`, when `install-stamp.json` records them;
- ComfyUI's `.venv`, when `install` or `update` created it, and an old venv that `update` left
  aside as `<ComfyUI.Dir>.local-ai-old-venv`;
- the files server, `files.key` and mcpo's configuration;
- the working folders of the image gate and mcpo in `%LOCALAPPDATA%\local-ai`;
- what an interrupted install left beside ComfyUI: `<ComfyUI.Dir>.local-ai-clone` and
  `models\.local-ai-download`;
- the Ollama model `local-chat`.

Last it quits the Ollama app when the launcher started it, as `stop` does. It keeps Ollama, uv,
Git, Node.js and every other Ollama model, the weights of `Model.Source` included. It prints the
`winget uninstall` commands for Ollama, uv and Git, and for Node.js only when `install` put it
in. Your data stays as well.

For a release install, it then removes the launcher's folder from your user Path. A hidden
process waits for the window to close, then deletes that folder and nothing else. It keeps the
folder when `install.ps1` set it up again in the meantime. After 15 minutes it gives up, and
`%TEMP%\local-ai-uninstall-cleanup.log` says why; then delete the folder by hand.

When an earlier step failed, uninstall keeps the launcher, so that you can run it again.

`local-ai uninstall -RemoveData` also deletes, after you type `delete`:

- Open WebUI's data folder: accounts, chats, uploads, knowledge and its secret key;
- the ComfyUI checkout, with its models and output, only when `install` cloned it;
- `%LOCALAPPDATA%\local-ai`: `settings.psd1`, the state files, the logs and Open WebUI's
  backups. When uninstall keeps an Ollama app the launcher started running, as `stop` would,
  it says so: once `state.json` is gone, quit that app from its tray icon.

It never deletes `Files.Root`, `OLLAMA_MODELS`, a ComfyUI checkout that `install` did not
clone, your profile or other system folders, or the launcher's own folder unless it is a release
install in `%LOCALAPPDATA%\Programs\local-ai-launcher`.

## What status checks

`status` reads only. It never starts the Ollama app. Its sections are:

- **Launcher**: the version that `VERSION` names, shown as `Launcher X.Y.Z`, the repository and
  state folder, another run in progress, settings that do not load, and packaged-app
  redirection. It also says whether the
  launcher is a release install, a git checkout or another folder. For a release install it
  shows:
  - its folder and the version that `current` names;
  - whether every file of that version matches its manifest (degraded when not);
  - whether the version before is kept for a rollback;
  - the latest release that the last check found, with a line when a newer one is out and the
    date of a check older than 7 days. It reads that from `state.json` and never asks GitHub.

  `-Json` adds `launcher.kind`, `launcher.latest`, `launcher.checkedAt`,
  `launcher.updateAvailable` and `launcher.checkError`.
- **Ollama**: the version, whether the launcher started the Ollama app, whether it listens
  beyond loopback, the loaded models and their share of VRAM, whether
  `local-chat` exists, and superseded aliases it still holds.
- **Services**: each service's process, port, version and pin. An advice line names a running
  service that still uses older settings than `start` would give it now, with the command that
  fixes it; Open WebUI is compared only while every other service runs. A change `start` does not
  record, such as `ComfyUI.Args` or a new `files.key`, shows no line.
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
of each (`Logs.Keep`). Each run also writes a transcript there. Those of `status` and
`uninstall` go to `%TEMP%`. The newest 20 transcripts of each verb are kept, for at most 14
days. When a verb stops on an error, it prints the path of its transcript.

## What can go wrong

Each problem links to the section that explains it.

- **"The term 'Get-FileHash' is not recognized" from PowerShell 7:**
  [Where to run it](#where-to-run-it).
- **Every verb but `status` refuses to run:** [Where to run it](#where-to-run-it).
- **Windows refuses to run downloaded scripts:**
  [Install from a git clone](#install-from-a-git-clone).
- **`start` stops at once with exit code 1:** [Commands](#commands).
- **`status` warns that Ollama listens beyond loopback:** [What it runs](#what-it-runs).
- **A reload of `local-chat` after an image fails with `CUDA error: shared object initialization
  failed`:** [Page file](#page-file).
- **ComfyUI and the image gate fail or hang:** [Images](#images).
- **The file tools stay off, with a warning:** [File tools](#file-tools).
- **A file-tool call fails, or Open WebUI keeps the old address or key of the file tools:**
  [File tools](#file-tools).
- **A change in *Admin Settings* reverts at the next start:** [Settings](#settings).
- **`update` stops with `Update changed nothing`:** [The launcher](#the-launcher).
- **A verb stops on an error:** [Logs](#logs).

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

## Releases

A release on the [Releases page](https://github.com/Ochsyp/local-ai-launcher/releases) holds three
files:

- `local-ai-launcher-X.Y.Z.zip`: the folder `local-ai-launcher-X.Y.Z` with `local-ai.cmd`, `src`,
  `config`, `VERSION`, this README, the CHANGELOG, LICENSE and SECURITY.md, and the manifest
  `local-ai-release.json`, which lists the SHA-256 of every other file. The tests, CI and the
  other development files stay in the repository.
- `install.ps1`: the zip's `src\install.ps1`, which installs a release; see
  [Install from a release](#install-from-a-release).
- `SHA256SUMS`: the SHA-256 of the zip and of `install.ps1`.

GitHub Actions builds them from the commit that the tag `vX.Y.Z` names, and signs a build
provenance attestation for each of them. A published release is immutable: its files and its tag
cannot change.

To check a download, compare its SHA-256 with the line in `SHA256SUMS`:

```powershell
(Get-FileHash -Algorithm SHA256 .\local-ai-launcher-X.Y.Z.zip).Hash.ToLowerInvariant()
Get-Content .\SHA256SUMS
```

The GitHub CLI also checks where the zip came from, and that the release is the one GitHub
attested:

```text
gh attestation verify local-ai-launcher-X.Y.Z.zip --repo Ochsyp/local-ai-launcher --signer-workflow Ochsyp/local-ai-launcher/.github/workflows/release.yml --source-ref refs/heads/main --deny-self-hosted-runners
gh release verify vX.Y.Z --repo Ochsyp/local-ai-launcher
gh release verify-asset vX.Y.Z local-ai-launcher-X.Y.Z.zip --repo Ochsyp/local-ai-launcher
```

[CONTRIBUTING.md](https://github.com/Ochsyp/local-ai-launcher/blob/main/CONTRIBUTING.md), which
the zip leaves out, describes how a release is made and what each one holds.

## Security notes

[SECURITY.md](SECURITY.md) covers security and how to report a vulnerability.

## Development

[CONTRIBUTING.md](https://github.com/Ochsyp/local-ai-launcher/blob/main/CONTRIBUTING.md) says how
a change is made and checked; [CHANGELOG.md](CHANGELOG.md) lists the changes.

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
tests\test_image_gate.py            unittest tests for the image gate
tests\run-checks.ps1                runs PSScriptAnalyzer and the Pester tests
tests\requirements.txt              Python packages the image gate tests need, pinned with hashes
tests\requirements-live.txt         the uv that only the live check uses, pinned with hashes
ci\lint.ps1, ci\test.ps1            the CI stages lint and test: run-checks.ps1, the image gate tests,
                                    and on CI the live check of the files server
ci\files-server-live.ps1            the live check: installs the pinned mcpo and files server and checks them
ci\release-build.ps1                the release build that the standard's release.yml runs
PSScriptAnalyzerSettings.psd1       PSScriptAnalyzer rules
.githooks\                          the standard's hooks: no commit or push to main, no private data
.github\standard.conf               this repository's settings for the repository standard
.github\standard\                   the standard's tools and tests; MANIFEST lists every copy
.github\                            CI, secret scan, Dependabot and the pull request template
.github\workflows\                  the standard's workflows: ci, release, image and secret-scan
.github\workflows\release.yml       the standard's release workflow: builds, drafts and checks releases
.github\scripts\                    the zip build behind ci\release-build.ps1
.editorconfig, .gitattributes       editor settings and line endings
.shellcheckrc                       ShellCheck settings for the standard's shell scripts
.gitignore                          keeps secrets, weights and logs out of git
VERSION                             the launcher's version, X.Y.Z
```

## Third-party software

The launcher downloads and runs third-party software and model weights: Ollama, uv, Python,
Open WebUI, Git, ComfyUI, PyTorch, Node.js, mcpo, the MCP files server, their dependencies,
and the chat and image models. Each is under its own licence. None of it is redistributed here.

## License

MIT License.
