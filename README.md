# local-ai-launcher

[![CI](https://github.com/Ochsyp/local-ai-launcher/actions/workflows/ci.yml/badge.svg)](https://github.com/Ochsyp/local-ai-launcher/actions/workflows/ci.yml)

A launcher that installs and runs a private AI stack for chat and images on one Windows PC with
an NVIDIA GPU. The chats and images stay on that PC. It runs on Linux too, with menu entries
in place of the Start menu shortcuts; see [On Linux](#on-linux).

The stack:

- **Ollama** serves the chat model `local-chat`.
- **Open WebUI** is the chat front end.
- **ComfyUI** draws images.
- An **image gate** frees the GPU for each image.
- Optional **file tools** let the model read one folder.

`local-ai.cmd` installs, starts, stops, checks, updates and removes the stack.
[What runs, and how](docs/services.md) shows the parts and how they talk.

## Who it is for

It assumes a single-user Windows 10 or 11 or Linux PC that you trust. The stack is not for sharing
over a network.

## What you need

- Windows 10 or 11 with `winget`.
- Windows PowerShell 5.1: `local-ai.cmd` runs `powershell.exe`, not PowerShell 7.
- An NVIDIA GPU for images, with a driver for the CUDA 13.0 builds of PyTorch that ComfyUI
  gets. Chat uses the GPU too.
  - The settings are tuned for an NVIDIA GPU with a mid-range amount of VRAM.
  - `local-chat` reads images, so it needs about 2 GB of VRAM beyond the text model.
- Free disk space. `install` checks each part first and wants its size plus 10 percent:

  | Part | Size |
  |---|---|
  | the chat model | about 8.3 GB |
  | Open WebUI | about 3 GB |
  | ComfyUI's environment | about 4.6 GB |
  | the image checkpoint | about 6.9 GB |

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
install fails, chat still works: `install` warns that images are not set up.

## Get it

1. On the [Releases page](https://github.com/Ochsyp/local-ai-launcher/releases), download
   `install.ps1` and `SHA256SUMS` of the newest release into one folder.
2. Open Windows PowerShell in that folder. Check `install.ps1`: its SHA-256 must match its line
   in `SHA256SUMS`. This prints `True` when they match:

   ```powershell
   (Get-Content .\SHA256SUMS) -contains ((Get-FileHash -Algorithm SHA256 .\install.ps1).Hash.ToLowerInvariant() + '  install.ps1')
   ```

   When it prints `False`, do not run the file. Delete both files and download them again; when
   it still prints `False`, open an issue.

   With the GitHub CLI you can also check that the file belongs to the release; see
   [Install from a release](docs/install.md#install-from-a-release).
3. Only when it printed `True`: in the same window, unblock the file and run it. While another
   release is installed and whole, it refuses:
   - when the release `install.ps1` gets is newer than the installed one, run `local-ai update`
     instead;
   - when the installed release is newer than the one `install.ps1` gets, it never goes back.
     `local-ai update -Rollback` returns to the version before the installed one, which need not
     be the one you asked for.

   ```powershell
   Unblock-File .\install.ps1
   powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\install.ps1 -AddToPath
   ```

4. Open a new console window, then go on with [Use it](#use-it). On a PC where the launcher ran
   before, `install.ps1` names `local-ai status` instead of `local-ai install`. It says whether
   `local-ai update` should bring the parts to the new version's pins.

[Installing the launcher](docs/install.md) has the details:

- what `install.ps1` checks, its options and when it refuses;
- the one-line install, and what it trusts;
- an install from a git clone;
- where to run the launcher, and where not.

## Use it

1. Open a console window or Windows Terminal. Do not use a terminal inside a packaged app; see
   [Where to run it](docs/install.md#where-to-run-it).
2. Run `local-ai install`. The first install downloads several GB. From a git clone, run
   `.\local-ai.cmd install` in its folder; see
   [Install from a git clone](docs/install.md#install-from-a-git-clone) first.
3. Run `local-ai start`. The browser opens Open WebUI at `http://127.0.0.1:8080`. The first
   start can take up to 10 minutes, while Open WebUI downloads its embedding model.
4. Create your account. On a fresh data folder the first account becomes the admin; see
   [Signing in](docs/settings.md#signing-in).
5. Optionally run `local-ai shortcuts` for the Start menu; see
   [Start menu shortcuts](docs/reference.md#start-menu-shortcuts).

The verbs:

| Command | What it does |
|---|---|
| `local-ai install` | Installs what is missing, as the settings ask. |
| `local-ai start [-NoBrowser]` | Starts the stack and opens the chat page, unless `-NoBrowser`. |
| `local-ai stop` | Stops what `start` started and unloads `local-chat`. |
| `local-ai status [-Json]` | Reports what runs and what needs attention. |
| `local-ai update [-Tools] [-Rollback]` | Brings a release install of the launcher to its latest release, and every part to its pin, after you confirm the plan. |
| `local-ai uninstall [-RemoveData]` | Removes what `install` set up, after you confirm. `-RemoveData` also deletes the data folders. |
| `local-ai shortcuts [-Remove]` | Creates or removes the Start menu shortcuts, on Linux the menu entries. |

[Commands and status](docs/reference.md) says what each verb does in full, and its exit codes.

`local-ai` works in any window once the launcher's folder is on your Path. In a folder you do
not trust, run it from PowerShell; [Launcher updates](SECURITY.md#launcher-updates) says why, and
[Running it](docs/reference.md#running-it) where else it works.

**Check that it works:** run `local-ai status`. Exit code 0 (`$LASTEXITCODE` in PowerShell) means everything the settings turn
on runs and is healthy; [What status checks](docs/reference.md#what-status-checks) lists its
sections.

To change a setting, put it in `%LOCALAPPDATA%\local-ai\settings.psd1`; see
[Settings](docs/settings.md). To keep the launcher current, run `local-ai update`; see
[Updates, backups and uninstall](docs/updates.md).

## On Linux

On Linux the launcher runs the whole stack from a release install or a git clone: Ollama,
`local-chat`, Open WebUI, ComfyUI with the image gate, and the file tools. It does so with every
verb; `shortcuts` makes menu entries, see
[Start menu shortcuts](docs/reference.md#start-menu-shortcuts).

You need:

- PowerShell 7.5 or later (`pwsh`), from your distribution or from Microsoft;
- `git`, `tar`, `zstd` and `setsid` (part of util-linux), from your distribution;
- the NVIDIA driver, for chat on the GPU, and version 580 or newer for images;
- free disk space as in [What you need](#what-you-need), plus:
  - about 5 GB for Ollama;
  - about 2.6 GB more for ComfyUI's environment;
  - with the file tools, about 0.3 GB for Node.js.

No step needs root. `install` downloads the pinned uv and Ollama, and Node.js for the file
tools, into `~/.local/share/local-ai/tools`. It checks each against its SHA-256 before it
unpacks it.
It then removes the earlier versions it downloaded there, unless a program still runs from one.
uv puts Open WebUI in `~/.local/share/uv` and `~/.local/bin`; Ollama keeps the model in
`~/.ollama`.

ComfyUI, its environment and the image checkpoint go in `~/ComfyUI`. On Linux, PyTorch takes
NVIDIA's CUDA libraries into that environment as packages of their own, at the versions PyTorch
pins; see [Images](docs/services.md#images).

Release 1.3.0 and newer install on Linux too. To install the latest release, download
`install.ps1` and `SHA256SUMS` from it, check the script, and run it:

```sh
curl -fsSLO https://github.com/Ochsyp/local-ai-launcher/releases/latest/download/install.ps1
curl -fsSLO https://github.com/Ochsyp/local-ai-launcher/releases/latest/download/SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
pwsh -NoProfile -File ./install.ps1 -AddToPath
local-ai install
local-ai start
```

The launcher goes into `~/.local/share/local-ai-launcher`, and `-AddToPath` links `local-ai` in
`~/.local/bin`; see [On Linux](docs/install.md#on-linux). From a git clone instead:

```sh
git clone https://github.com/Ochsyp/local-ai-launcher.git
cd local-ai-launcher
./local-ai install
./local-ai start
```

When Ollama does not answer, `install`, `start`, `update` and `uninstall` run `ollama serve`
themselves, on `127.0.0.1` only by default, and `stop` ends it again. An Ollama that
already answers on its port, such as a system service, is used as it is and never stopped.
Settings go in `~/.config/local-ai/settings.psd1`; the data, logs and state go in
`~/.local/share/local-ai`. Both follow `XDG_CONFIG_HOME` and `XDG_DATA_HOME`.

While `install` and `update` run, `systemd-inhibit` keeps the PC from going idle or to sleep
when it is on `PATH`; closing a laptop's lid still suspends it.

`update` brings uv, Ollama and Node.js to their pins too, and `uninstall` removes the ones
`install` downloaded; see [On Linux](docs/updates.md#on-linux). A release install updates itself
with `update`, as on Windows; update a git clone with `git pull`.

## What can go wrong

| What you see | Where the fix is |
|---|---|
| Every verb but `status` refuses to run | [Where to run it](docs/install.md#where-to-run-it) |
| Windows refuses to run downloaded scripts | [Install from a git clone](docs/install.md#install-from-a-git-clone) |
| `start` stops at once with exit code 1 | [Commands](docs/reference.md#commands) |
| `status` warns that Ollama listens beyond loopback | [What it runs](docs/services.md#what-it-runs) |
| A reload of `local-chat` after an image fails with `CUDA error: shared object initialization failed` | [Page file](docs/services.md#page-file) |
| ComfyUI and the image gate fail or hang | [Images](docs/services.md#images) |
| The file tools stay off, with a warning | [The folder check](docs/file-tools.md#the-folder-check) |
| A file-tool call fails, or Open WebUI keeps the old address or key of the file tools | [Restarts](docs/file-tools.md#restarts) |
| A change in *Admin Settings* reverts at the next start | [Open WebUI's environment](docs/settings.md#open-webuis-environment) |
| `update` stops with `Update changed nothing` | [The launcher](docs/updates.md#the-launcher) |
| A verb stops on an error | [Logs](docs/reference.md#logs) |

## Where the details are

| Page | What it holds |
|---|---|
| [Installing the launcher](docs/install.md) | install from a release or a git clone, where to run it, checking a release |
| [What runs, and how](docs/services.md) | the services, the Ollama app, images and the image gate, coding tools |
| [File tools](docs/file-tools.md) | turning them on, the folder checks, their limits |
| [Settings](docs/settings.md) | `settings.psd1`, the common keys, signing in |
| [Updates, backups and uninstall](docs/updates.md) | how the launcher and the parts update, rollback, uninstall |
| [Commands and status](docs/reference.md) | every verb, exit codes, shortcuts, status, logs, where data lives |
| [SECURITY.md](SECURITY.md) | what the stack trusts and protects, and how to report a vulnerability |
| [CHANGELOG.md](CHANGELOG.md) | the changes of each release |
| [CONTRIBUTING.md](https://github.com/Ochsyp/local-ai-launcher/blob/main/CONTRIBUTING.md) | how a change is made and checked, and how a release is made |

## What is in the repository

```text
local-ai.cmd       entry point; runs src\local-ai.ps1 in Windows PowerShell 5.1
local-ai           entry point on Linux; runs src/local-ai.ps1 in PowerShell 7.5 or later
src\               the module LocalAI.psm1, its verb parser and the image gate; install.ps1
                   installs a release and holds a copy of the module's release functions
config\            defaults.psd1 with every setting and pin, the local-chat Modelfile,
                   ComfyUI's workflow and torch pins, the files server's lockfile
docs\              the pages above, shipped in the release zip; release-contract.md and
                   writing.md are for contributors and stay out of it
tests\             Pester tests, one file per area, the image gate's unittest, stand-ins for
                   Ollama and Open WebUI, and run-checks.ps1, which runs PSScriptAnalyzer and Pester
ci\                the CI stages lint, test and system, the files server's live check, the release
                   build
.github\           the repository standard's workflows and tools, standard.conf and Dependabot
.githooks\         the standard's hooks: no commit or push to main, no private data
```

## Third-party software

The launcher downloads and runs third-party software and model weights:

- Ollama, uv, Python, Open WebUI, Git, ComfyUI, PyTorch and Node.js;
- mcpo, the MCP files server, and their dependencies;
- the chat and image models.

Each is under its own licence. None of it is redistributed here.

## License

MIT License.
