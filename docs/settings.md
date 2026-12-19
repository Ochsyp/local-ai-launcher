# Settings

This page says how to change a setting, lists the common keys, and says how signing in works:

- [How settings work](#how-settings-work), with an example;
- [Common keys](#common-keys);
- [Open WebUI's environment](#open-webuis-environment);
- [The services' environment](#the-services-environment): what Open WebUI, ComfyUI and the
  image gate inherit;
- [Signing in](#signing-in).

## How settings work

`config\defaults.psd1` holds every default and every version pin. To change a setting, put
the same keys in `%LOCALAPPDATA%\local-ai\settings.psd1`, on Linux in
`~/.config/local-ai/settings.psd1` (below `XDG_CONFIG_HOME` when that is a full path). The
launcher does not create that file: create it as plain text when you first change a setting, and
check that its name does not end in `.txt`. Create its folder too when it is missing.
Do not edit `config\defaults.psd1` itself.

- Tables merge key by key. Single values and lists replace the default.
- An unknown key, a value of the wrong kind or a `settings.psd1` that does not load is an error.
  Then only `stop`, `status` and `uninstall` run until you fix it.
- `%VAR%` expands in every string. Paths that start with `config\` are relative to the
  repository.

The pages write a key inside a table as `OpenWebUI.Env`. In `settings.psd1` that is
`OpenWebUI = @{ Env = @{ ... } }`, and all keys of one table go into one entry: a name twice is an
error.

Here is an example `settings.psd1`. It turns on the file tools at `C:\AI-Files`, a folder you create
first, and repeats the default of `Images.UnloadChat`, as an example of a second table:

```powershell
@{
    Files     = @{ Root = 'C:\AI-Files' }
    Images    = @{ UnloadChat = $true }
}
```

You can add this line inside the `@{ }`, merged with any `OpenWebUI` entry there, but not
before the first `start` has downloaded Open WebUI's embedding model.
It makes later starts use the local copy of the model only:

```powershell
    OpenWebUI = @{ Env = @{ RAG_EMBEDDING_MODEL_AUTO_UPDATE = 'False' } }
```

## Common keys

| Key | Default | Purpose |
|---|---|---|
| `Model.Alias` | `'local-chat'` | The model name Open WebUI and coding tools use. It stays when the weights change. |
| `Model.Modelfile` | `'config\local-chat.Modelfile'` | Context length (32768), template and sampling. A copy at `%LOCALAPPDATA%\local-ai\local-chat.Modelfile`, on Linux `~/.config/local-ai/local-chat.Modelfile`, replaces it. |
| `Model.SupersededAliases` | `@()` | Aliases of earlier chat models, never `Model.Alias` or `Model.Source`; see [What status checks](reference.md#what-status-checks) and [The parts](updates.md#the-parts). |
| `Ports.OpenWebUI`, `.ComfyUI`, `.Files`, `.ImageGate` | 8080, 8188, 8189, 8190 | Loopback ports, each from 1024 to 65535 and distinct. |
| `Ollama.Url` | `''` | The Ollama server; see [Ollama.Url](#ollamaurl) below the table. |
| `Images.Enabled` | `$true` | `$false` skips ComfyUI and turns Open WebUI's image button off; see [Images](services.md#images). |
| `Images.UnloadChat` | `$true` | Send images through the image gate, which unloads `local-chat` first; see [The image gate](services.md#the-image-gate). |
| `Files.Root` | `''` | The folder for the file tools; empty turns them off. See [File tools](file-tools.md). |
| `OpenWebUI.Env` | a table | Open WebUI's environment for every start; see below. |
| `OpenWebUI.InheritEnvironment` | `@()` | More variable names that Open WebUI inherits from the window that runs `start` or `update`, such as `HTTPS_PROXY`; see [The services' environment](#the-services-environment). |
| `OpenWebUI.DataDir` | `'%LOCALAPPDATA%\open-webui'` | Open WebUI's data folder. On Linux `~/.local/share/open-webui`, below `XDG_DATA_HOME` when that is a full path. |
| `OpenWebUI.ExcludeNewer`, `HfCli.ExcludeNewer` | a UTC time | The time limit for Open WebUI's and the `hf` CLI's dependencies; see [ExcludeNewer](#excludenewer) below the table. |
| `ComfyUI.Dir` | `'%USERPROFILE%\ComfyUI'` | The ComfyUI checkout, at most 133 characters on Windows. On Linux `~/ComfyUI`. |
| `ComfyUI.InheritEnvironment` | `@()` | More variable names that ComfyUI, not the image gate, inherits from the window that runs `start` or `update`; see [The services' environment](#the-services-environment). |
| `Update.KeepBackups` | 3 | How many of its own Open WebUI backups `update` keeps; see [Backups](updates.md#backups). |
| `Launcher.CheckForUpdates` | `$true` | Whether `start` checks for a newer launcher; see [The check at start](updates.md#the-check-at-start). |
| `Launcher.KeepVersions` | 2 | How many launcher versions `update` keeps at least, from 2 to 5; the versions it needs stay as well, see [The launcher](updates.md#the-launcher). |
| `Launcher.RequireImmutable` | `$true` | Install only immutable releases (see [Releases](install.md#releases)); see [The launcher](updates.md#the-launcher). |
| `Launcher.Repo` | `'Ochsyp/local-ai-launcher'` | The GitHub repository whose releases `update` installs. Another one runs whatever its owner publishes; see [Launcher updates](../SECURITY.md#launcher-updates). |
| `Tools.Uv`, `Tools.Ollama`, `Tools.Node` | pinned | On Linux, the uv, Ollama and Node.js (with `Files.Root` set) that `install` downloads and `update` brings to these pins. See [On Linux](updates.md#on-linux). |

### Ollama.Url

Empty means `OLLAMA_HOST`, else `http://127.0.0.1:11434`, the `ollama` program's default. A set
value must name the server the `ollama` program uses; if not, `install`, `start` and `update`
stop with exit code 1. The `ollama` program follows only `OLLAMA_HOST` in the launcher's window,
or that default when it is unset.

To point `Ollama.Url` at another server, follow *Another Ollama server* in
[The Ollama app](services.md#the-ollama-app).

### ExcludeNewer

`OpenWebUI.ExcludeNewer` and `HfCli.ExcludeNewer` make Open WebUI's and the `hf` CLI's
dependencies install as they stood at this time, as mcpo's and ComfyUI's do.

- uv then finds no release newer than this time, the pinned one included. So when you raise
  `OpenWebUI.Version` or `HfCli.Version`, move this time past that release too, or empty it to
  lift the limit.
- A change makes `update` reinstall Open WebUI, after a backup.

## Open WebUI's environment

`OpenWebUI.Env` accepts any key, and an empty value removes the variable. A key matches the
variable in any case, on Linux too, so `database_url` replaces `DATABASE_URL`. It can also override
the safety defaults that [Open WebUI](../SECURITY.md#open-webui) in SECURITY.md lists; keep them.
`NO_PROXY` and `DEFAULT_MODEL_METADATA` are the exceptions: the launcher merges them with its own
values.

Open WebUI runs with `ENABLE_PERSISTENT_CONFIG` set to `False`, so `OpenWebUI.Env` wins over the
database. A change in *Admin Settings* reverts at the next start, and a lasting setting goes in
`OpenWebUI.Env`.

The launcher sets some variables itself, such as `DATA_DIR`, `OLLAMA_BASE_URL`, the image keys
and `TOOL_SERVER_CONNECTIONS`. It ignores those in `OpenWebUI.Env` with a warning.

Open WebUI reads its environment only when it starts, so run `stop` and then `start` after a change.
A setting in your Windows user variables does not reach Open WebUI by itself: put it in
`OpenWebUI.Env`, or name it in `OpenWebUI.InheritEnvironment` (see
[The services' environment](#the-services-environment)).

## The services' environment

A service inherits only an allow-list of environment variables, so a secret in another variable
does not reach it; [Environment of the other services](../SECURITY.md#environment-of-the-other-services)
in SECURITY.md says what that protects.

mcpo and the files server inherit only the environment variables that Windows, Python and
Node.js need. Their list is fixed, and neither `InheritEnvironment` setting adds to it.

Open WebUI, ComfyUI and the image gate get an allow-list. Of the variables that hold a value in
the window that runs `start` or `update`, each inherits only these, besides those the launcher
sets for it:

- All three: what Windows and Python need, listed below.
- Open WebUI also: `HF_HOME`, `HF_HUB_CACHE`, `HUGGINGFACE_HUB_CACHE`, `XDG_CACHE_HOME` and
  `SENTENCE_TRANSFORMERS_HOME`, which say where its embedding model is kept, and
  `HF_HUB_OFFLINE`.
- ComfyUI also: `CUDA_VISIBLE_DEVICES` and `CUDA_DEVICE_ORDER`, which choose its GPU,
  `PYTORCH_CUDA_ALLOC_CONF`, `PYTORCH_ALLOC_CONF` and `CUDA_PATH`.
- The names in `OpenWebUI.InheritEnvironment` and `ComfyUI.InheritEnvironment`. ComfyUI's list
  does not apply to the image gate.

What Windows and Python need:

```text
SystemRoot  SystemDrive  windir  ComSpec  PATHEXT  Path  TEMP  TMP  USERPROFILE  HOMEDRIVE
HOMEPATH  USERNAME  USERDOMAIN  COMPUTERNAME  APPDATA  LOCALAPPDATA  ProgramData
ALLUSERSPROFILE  PUBLIC  ProgramFiles  ProgramFiles(x86)  ProgramW6432  CommonProgramFiles
CommonProgramFiles(x86)  CommonProgramW6432  OS  NUMBER_OF_PROCESSORS  PROCESSOR_ARCHITECTURE
PROCESSOR_IDENTIFIER  PROCESSOR_LEVEL  PROCESSOR_REVISION  DriverData
```

On Linux, what the system and Python need is this list instead:

```text
PATH  HOME  USER  LOGNAME  SHELL  LANG  LANGUAGE  LC_ALL  LC_CTYPE  LC_MESSAGES  LC_NUMERIC
LC_TIME  LC_COLLATE  TZ  TMPDIR  XDG_DATA_HOME  XDG_CONFIG_HOME  XDG_CACHE_HOME  XDG_STATE_HOME
XDG_RUNTIME_DIR
```

**Proxies and CA bundles.** Proxy variables, such as `HTTPS_PROXY`, are not on the lists, since a
proxy address can hold a user name and password. Neither are CA-bundle variables such as
`SSL_CERT_FILE`. Add them to one of the two `InheritEnvironment` settings when a service needs
them.

- For a proxy, `OpenWebUI = @{ InheritEnvironment = @('HTTPS_PROXY') }` passes the window's value on to
  Open WebUI and keeps the address out of `settings.psd1`.
- A listed variable reaches the service with its value, which Open WebUI and the tools and
  functions inside it can read. So prefer a proxy that needs no password in its address.

**Names no service inherits:** a name ending in `_TOKEN` or `_API_KEY`, and `PYTHONHOME`,
`PYTHONPATH`, `PYTHONSTARTUP`, `PYTHONUSERBASE`, `NODE_OPTIONS` and `NODE_PATH`.

Such a name reaches a service only with a value the launcher sets, for example from
`OpenWebUI.Env`. The settings check refuses these names in the two lists.

`start` warns when it reuses an Open WebUI or a ComfyUI that an earlier start left running with
other inherited variables, such as one by an older launcher. Such a service keeps its
environment until `local-ai stop`.

**Ollama** gets no allow-list: the Ollama app, and on Linux the `ollama serve` that the launcher
runs; see [Environment of the other services](../SECURITY.md#environment-of-the-other-services)
in SECURITY.md.

## Signing in

Open WebUI runs with `WEBUI_AUTH` set to `True` and `ENABLE_SIGNUP` set to `False`. On a fresh
data folder, Open WebUI 0.12.4 still lets the first account sign up, and that account becomes
the admin. After that, sign-up is closed. A data folder that already holds accounts keeps them.
For Open WebUI's other safety settings, see [Open WebUI](../SECURITY.md#open-webui).
