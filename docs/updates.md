# Updates, backups and uninstall

`local-ai update` brings the launcher to its latest release and every part to its pin. This
page says:

- how [the launcher](#the-launcher) updates, how to [roll it back](#rollback), and how `start`
  [checks for a newer release](#the-check-at-start);
- how [the parts](#the-parts) update, and which [backups](#backups) `update` keeps;
- what [`uninstall`](#uninstall) removes and keeps.

## The launcher

For a release install, `local-ai update` first asks GitHub for the latest release of
`Launcher.Repo`, and waits at most 15 s. It takes only a release that:

- is tagged `vX.Y.Z`;
- is no draft or prerelease;
- is immutable, while `Launcher.RequireImmutable` is on.

```mermaid
flowchart TD
  A["Ask GitHub for the<br>latest release"] --> B{"Newer than the<br>running version?"}
  B -->|no| P["Update the parts only"]
  B -->|yes| C["Download its zip<br>into staging"]
  C --> D{"SHA-256 and<br>manifest match?"}
  D -->|no| X["Update changed nothing"]
  D -->|yes| E["Move it into versions\vX.Y.Z"]
  E --> F["New version shows the plan"]
  F --> G{"Yes?"}
  G -->|no| N["Nothing changes;<br>it waits in versions"]
  G -->|yes| H["Stop what runs, point current,<br>update shortcuts and parts"]
  G -->|"yes, only the<br>launcher changes"| L["Point current;<br>what runs keeps running"]
```

When that release is newer than the version that runs, `update`:

1. downloads its zip into `staging`;
2. checks the zip's SHA-256 against the digest GitHub lists, and every file against the
   manifest, which must name the commit of the tag;
3. moves the release into `versions\vX.Y.Z`. Up to here it asks no question and changes
   nothing that runs;
4. hands over to the new version, whose `update` shows the plan and asks once. The plan starts
   with `Launcher: vOLD -> vNEW (<repository>, sha256:<digest>)`, then lists the parts against
   the new version's pins.

On yes, it:

1. stops what runs;
2. points `current` at the new version;
3. brings the Start menu shortcuts up to date when there are any (see
   [Start menu shortcuts](reference.md#start-menu-shortcuts));
4. then updates the parts.

When only the launcher changes, it points `current` at once, and what runs keeps running until
the next start.

On no, nothing changes, and the new version waits in `versions` for the next run. When not
everything can be stopped, nothing changes either. [Exit codes](reference.md#exit-codes) gives
the codes.

- `update` says when the launcher is at the latest release, and never installs an older one.
- When the release or its zip fails a check, `update` stops with `Update changed nothing`, and
  updates no part either.
- Without network, or when GitHub does not answer or limits the requests, it warns that it could
  not check. It keeps the launcher as it is, and goes on with the parts.
- Once the new version is in `versions`, `update` deletes the oldest others beyond
  `Launcher.KeepVersions`. It never deletes the new version, the active one, the one before
  it or the one that runs, so the default of 2 keeps three.

**A git checkout** never updates its own code: `update` says so and goes on with the parts.
Update it with git, as [Install from a git clone](install.md#install-from-a-git-clone) says, or
install a release. A release zip that you extracted by hand does not update itself either;
`install.ps1` sets up a release install that does.

### Rollback

`local-ai update -Rollback` goes back to the version before, which `status` names. That version
must still be in `versions` and match its manifest. It downloads no launcher.

1. It shows the plan, warns, and asks you to type `rollback`.
2. Then it runs that version's `update`, which checks the parts as every `update` does. Ollama
   must answer, and a ComfyUI that goes back to another tag needs the network for that check.
3. Its plan starts with `Launcher: vNEW -> vOLD` and asks once. Only its yes points `current`
   back and brings the parts back to that version's pins.

The launcher stays as it is, and `update -Rollback` can run again, in these cases:

- you answer no;
- that version does not accept your `settings.psd1`;
- a part cannot be checked;
- not everything can be stopped.

After a rollback, Open WebUI may meet data that the newer version has already migrated. Its
[backups](#backups) are the fallback.

### The check at start

For a release install, `start` checks for a newer release too, at most once per
`Launcher.CheckIntervalHours` (24, from 1 to 168) and for at most 5 s.

- When one is out, the start that checked prints one line that names `local-ai update` and the
  Start menu shortcut **Update Local AI**. Later starts in that interval print nothing.
- The check installs nothing and never changes the exit code.
- `Launcher = @{ CheckForUpdates = $false }` in `settings.psd1` turns that check off.

When `start` printed the line and ends with exit code 0, it waits for a key before it returns.
It waits only in a console window that reads the keyboard and shows the output. It never waits:

- when its input or output is redirected, as when a program runs it or reads what it prints;
- when the `powershell.exe` that runs `src\local-ai.ps1` has `-NonInteractive`. `local-ai.cmd`
  starts its PowerShell without it.

So a scheduled task that runs `local-ai start` where nobody can press a key should redirect its
input, as `cmd /c "local-ai start < NUL"` does, in a folder you trust.

## The parts

`local-ai update` compares what is installed with the pins in the [Settings](settings.md). When
something differs and you answer yes to its plan, it:

1. stops the stack, but not Ollama, which it still needs;
2. backs up Open WebUI's data to `%LOCALAPPDATA%\local-ai\backups` before it changes Open
   WebUI: `webui.db` with its `-wal` and `-shm` files, `.webui_secret_key`, `uploads`,
   `vector_db` and the old package versions;
3. updates Open WebUI, ComfyUI (moved to its tag), the file tools, the model and the
   checkpoint, as needed, and with `-Tools` also the winget packages of
   [What you need](../README.md#what-you-need);
4. starts the stack and checks each service;
5. rolls Open WebUI back when the new version fails the check: it reinstalls the old version
   with its saved package versions and restores the data from the backup;
6. when the update did not fail, offers to remove each superseded alias that Ollama still
   holds, with its own question;
7. leaves the stack running only when it ran before.

When everything already matches its pin, `update` changes nothing else but still makes that
offer.

An Ollama that answered when `update` began keeps running. If `update` had to start the
Ollama app, it quits that app when it finishes or stops early, unless the stack runs then.

**ComfyUI's venv.** `update` makes ComfyUI's `.venv` anew when it runs on the Microsoft Store
Python:

1. It moves it aside to `<ComfyUI.Dir>.local-ai-old-venv`.
2. It creates a new one on a uv-managed Python and installs the same pinned packages into it.
   uv takes them from its cache where it holds them, so PyTorch is not downloaded again.
3. It deletes the old venv once the new one passes the torch check, and moves it back when it
   does not.

Models, input, output, user and custom_nodes stay; packages that you added to the venv by hand
are not carried over.

**Winget packages.** Ollama's installer stops the Ollama app and any loaded model, so
`update -Tools` upgrades Ollama last. `-Tools` upgrades Node.js only when `install` put it in.
Run `local-ai install` first when `install-stamp.json` records no install yet.

### Backups

- A rollback moves the data the new version used to `backups\open-webui-failed-<time>`, which
  nothing deletes.
- `update` keeps the newest `Update.KeepBackups` of its own backups, and deletes older ones only
  after the new version passed the check.
- The backup that `install` makes of an existing `webui.db` stays as well.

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

Last it quits the Ollama app when the launcher started it, as `stop` does. It keeps:

- Ollama, uv, Git and Node.js;
- every other Ollama model, the weights of `Model.Source` included;
- your data.

It prints the `winget uninstall` commands for Ollama, uv and Git, and for Node.js only when
`install` put it in.

For a release install, it then removes the launcher's folder from your user Path. A hidden
process waits for the window to close, then deletes that folder and nothing else.

- It keeps the folder when `install.ps1` set it up again in the meantime.
- After 15 minutes it gives up, and `%TEMP%\local-ai-uninstall-cleanup.log` says why; then
  delete the folder by hand.

When an earlier step failed, uninstall keeps the launcher, so that you can run it again.

`local-ai uninstall -RemoveData` also deletes, after you type `delete`:

- Open WebUI's data folder: accounts, chats, uploads, knowledge and its secret key;
- the ComfyUI checkout, with its models and output, only when `install` cloned it;
- `%LOCALAPPDATA%\local-ai`: `settings.psd1`, the state files, the logs and Open WebUI's
  backups. When uninstall keeps an Ollama app the launcher started running, as `stop` would,
  it says so: once `state.json` is gone, quit that app from its tray icon.

It never deletes:

- `Files.Root` or `OLLAMA_MODELS`;
- a ComfyUI checkout that `install` did not clone;
- your profile or other system folders;
- the launcher's own folder, unless it is a release install in
  `%LOCALAPPDATA%\Programs\local-ai-launcher`.
