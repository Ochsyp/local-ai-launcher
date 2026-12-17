# Security policy

Use the launcher only on a single-user PC you trust; [Who it is for](README.md#who-it-is-for)
says what else it assumes.

<!-- standard:begin reporting -->
## Reporting a vulnerability

Report a vulnerability through GitHub's private vulnerability reporting: the **Security** tab,
then **Report a vulnerability**. Do not open a public issue.
<!-- standard:end reporting -->

Never paste tokens, keys or logs that contain them into issues, pull requests, reports or
commits.

## Network

- Open WebUI, ComfyUI, the image gate and mcpo listen on `127.0.0.1` only. The launcher drops
  flags such as `--listen`, `--enable-manager` and `--enable-cors-header` from `ComfyUI.Args`,
  which would open ComfyUI beyond this PC.
  Ollama is the exception; [What it runs](README.md#what-it-runs) in the README says how it is
  checked and what to do when it listens beyond loopback.
- Any program on this PC can reach these ports. Ollama and ComfyUI have no sign-in, so never
  expose the ports beyond the machine. The image gate refuses requests from web pages; see
  [The image gate](README.md#the-image-gate).

## Open WebUI

- Sign-in: see [Signing in](README.md#signing-in).
- `CORS_ALLOW_ORIGIN` names only its own two local addresses. `ENV` is `prod`, so Open WebUI
  does not serve `/docs` and `/openapi.json` at all.
- `CONTENT_SECURITY_POLICY` lets the page, and the HTML artifacts it renders from answers, load
  nothing from other hosts: `default-src`, `connect-src` and `form-action` are `'self'`, and
  `object-src` is `'none'`. Scripts keep `'unsafe-inline'` and `'unsafe-eval'`, which the UI
  needs.
- `DEFAULT_INTERFACE_SETTINGS` is `{"detectArtifacts":false,"iframeSandboxAllowScripts":false}`.
  So HTML in an answer opens as an artifact only on request and runs no scripts. Each account can
  change this under *Settings > Interface*.
- Web search, code execution, the code interpreter, community sharing, pip installs from tool
  front matter and the update check are off.
- `CORS_ALLOW_ORIGIN` follows `Ports.OpenWebUI` only. The other values are defaults: the
  launcher sets `ENABLE_SIGNUP`, and `config\defaults.psd1` holds the rest. `OpenWebUI.Env` in
  `settings.psd1` can change them, so keep them as they are.

## File tools

[File tools](README.md#file-tools) in the README describes them in full: why they are read-only,
which folders `start` refuses to serve, and their limits, the API key in `files.key` among them.
One more limit matters here: the files server checks a path, then reads the file or lists the
folder it checked (GHSA-p9cv-8g75-4xcg, fixed in 2.3.0, and GHSA-rq2p-q7c4-6g27, fixed in 2.4.0
and 2.4.1). On Windows those fixes only narrow the race: a program that can write in the folder
could still swap a subfolder for a link in between. So keep the folder one that only you write
to.

Since 2.4.0 the files server can also serve HTTP on a port. The launcher never turns that on, so
the server talks only to mcpo and opens no port. Its HTTP code still loads at every start, with
the packages `@modelcontextprotocol/node`, `@hono/node-server` and `hono`.

## Environment of the other services

mcpo and the files server inherit only the environment variables that Windows, Python and
Node.js need. Their list is fixed, and neither `InheritEnvironment` setting adds to it.

Open WebUI, ComfyUI and the image gate also get an allow-list. Of the variables that hold a
value in the window that runs `start` or `update`, each inherits only these, besides those the
launcher sets for it:

- All three: what Windows and Python need. These are `SystemRoot`, `SystemDrive`, `windir`,
  `ComSpec`, `PATHEXT`, `Path`, `TEMP`, `TMP`, `USERPROFILE`, `HOMEDRIVE`, `HOMEPATH`,
  `USERNAME`, `USERDOMAIN`, `COMPUTERNAME`, `APPDATA`, `LOCALAPPDATA`, `ProgramData`,
  `ALLUSERSPROFILE`, `PUBLIC`, `ProgramFiles`, `ProgramFiles(x86)`, `ProgramW6432`,
  `CommonProgramFiles`, `CommonProgramFiles(x86)`, `CommonProgramW6432`, `OS`,
  `NUMBER_OF_PROCESSORS`, `PROCESSOR_ARCHITECTURE`, `PROCESSOR_IDENTIFIER`, `PROCESSOR_LEVEL`,
  `PROCESSOR_REVISION` and `DriverData`.
- Open WebUI also: `HF_HOME`, `HF_HUB_CACHE`, `HUGGINGFACE_HUB_CACHE`, `XDG_CACHE_HOME` and
  `SENTENCE_TRANSFORMERS_HOME`, which say where its embedding model is kept, and
  `HF_HUB_OFFLINE`.
- ComfyUI also: `CUDA_VISIBLE_DEVICES` and `CUDA_DEVICE_ORDER`, which choose its GPU,
  `PYTORCH_CUDA_ALLOC_CONF`, `PYTORCH_ALLOC_CONF` and `CUDA_PATH`.
- The names in `OpenWebUI.InheritEnvironment` and `ComfyUI.InheritEnvironment`. ComfyUI's list
  does not apply to the image gate.

Proxy variables, such as `HTTPS_PROXY`, are not on the lists, since a proxy address can hold a
user name and password, and neither are CA-bundle variables such as `SSL_CERT_FILE`. Add them
to one of the two settings when a service needs them. For a proxy,
`OpenWebUI.InheritEnvironment = @('HTTPS_PROXY')` passes the window's value on to Open WebUI and
keeps the address out of `settings.psd1`. A listed variable reaches the service with its value,
which Open WebUI and the tools and functions inside it can read, so prefer a proxy that needs no
password in its address.

No service inherits a variable whose name ends in `_TOKEN` or `_API_KEY`, or `PYTHONHOME`,
`PYTHONPATH`, `PYTHONSTARTUP`, `PYTHONUSERBASE`, `NODE_OPTIONS` or `NODE_PATH`. Such a name reaches
a service only with a value the launcher sets, for example from `OpenWebUI.Env`; the settings check
refuses these names in the two lists. So a secret in another user or console variable, such as
`AWS_SECRET_ACCESS_KEY`, is not in the environment of Open WebUI or of the tools and functions that
run inside it, and a tool that reads its environment cannot reveal it.

The allow-lists cover only the environment. Code that runs inside a service runs as your
Windows user, so it can still read your user variables in the registry (`HKCU\Environment`) and
the files of your account, such as hf's token file and `files.key`.

`start` warns when it reuses an Open WebUI or a ComfyUI that an earlier start, such as one by an
older launcher, left running with other inherited variables. Such a service keeps its
environment until `local-ai stop`.

The Ollama app is not a service the launcher starts with an allow-list. When the launcher starts
it, itself or through `ollama list`, the app and the Ollama server it runs inherit the whole
environment of that window, and keep it until the app quits. An Ollama app that already ran keeps
the environment it started with. [What it runs](README.md#what-it-runs) in the README says when
`local-ai stop` quits the app and which apps it leaves running.

## Secrets

- Nothing secret is stored in this repository. `hf download` reads `HF_TOKEN` from the
  environment or from hf's own token file; the launcher never puts it on a command line.
- Open WebUI's signing key `.webui_secret_key` and its database `webui.db` live in its data
  folder; [Where data lives](README.md#where-data-lives) lists every location.
- `%LOCALAPPDATA%\local-ai\backups` holds copies of `webui.db` and `.webui_secret_key`: those
  that `update` and `install` make, and the data a rollback moves aside. Treat that folder as
  secret. `uninstall -RemoveData` deletes it.
- `.gitignore` blocks `.env` files except `.env.example`, `webui.db` with its `-wal`, `-shm` and
  `-journal` files, `.webui_secret_key` and mcpo's `files.key`, in case a data folder is ever
  redirected here.

The packaged-app check in [Where to run it](README.md#where-to-run-it) keeps the launcher's
files out of an app's private store. It is not a security control.

## Launcher updates

`local-ai update` and the check that `start` runs trust the releases of one GitHub repository,
`Launcher.Repo` (`Ochsyp/local-ai-launcher` by default); `install.ps1` always installs those of
`Ochsyp/local-ai-launcher`. [The launcher](README.md#the-launcher) in the README lists what they
check before they install a release. That trust rests on these points:

- They ask GitHub's API at `api.github.com` and download the zip, both over HTTPS, and .NET
  checks the server's certificate.
- The zip must hold one folder whose files match its manifest `local-ai-release.json`, with no
  file more, and no entry may land outside that folder. The
  [release contract](https://github.com/Ochsyp/local-ai-launcher/blob/main/CONTRIBUTING.md#release-contract)
  sets the zip's other limits.
- Nothing is signed with Authenticode, and the launcher does not check the build provenance
  attestation; `gh attestation verify` checks it by hand. So the checks catch a damaged download
  or a changed release, but not someone who can publish releases in that repository: whoever
  controls it controls the code the launcher runs.
- A `Launcher.Repo` in `settings.psd1` that names another repository trusts whoever publishes its
  releases in the same way, and `status` points it out. So treat `settings.psd1` like the launcher's
  code.
- An installed version never changes; `status` checks its files against its manifest.
  `local-ai.cmd` runs it with the execution policy `RemoteSigned`, after the check unblocked its
  files.
- The `local-ai.cmd` in `%LOCALAPPDATA%\Programs\local-ai-launcher` runs only from that folder.
  When `cmd.exe` finds it through the Path under a quoted name such as `"local-ai"`, it names the
  working folder as the file's own. The file then refuses, so it never runs a version that
  another folder holds. That does not cover a `local-ai.cmd` in the working folder itself:
  unless `NoDefaultCurrentDirectoryInExePath` is set, `cmd.exe` runs that one before the one on
  the Path, with or without quotes. In a folder you do not trust, run `local-ai` from
  PowerShell, which runs no command from the working folder, or run it by its full path.
- `install.ps1` checks a release with a copy of the same functions. Its one-liner runs the
  script itself unchecked; [Install from a release](README.md#install-from-a-release) says what
  that trusts and how to check the file first.

## Releases

[Releases](README.md#releases) in the README lists a release's three files and the commands that
check them. How they are built:

- `.github/workflows/release.yml` builds each release on GitHub's hosted runners from a commit
  on `main`, and only as a draft. The maintainer reviews and publishes it; publishing creates the
  tag. Each job gets only the permissions it needs. The job that writes the draft checks out only
  the standard's `.github/standard/bin` of that commit and runs its `release-draft`, never the
  launcher's own code or the build.
- GitHub records a release attestation for each published release.
- The build provenance attestations are signed through Sigstore's public-good instance and
  recorded in its public transparency log.
- `SHA256SUMS` and the manifest in the zip come with the release itself, so they show a damaged
  download but are no signature; the attestations show where the files came from.

<!-- standard:begin automated-checks -->
## Automated checks

- **Secret scan.** The `secret-scan` workflow runs gitleaks and this repository's rule packs over
  the commits of each pull request and each push to `main`. It scans the whole history every
  Monday and when run by hand.
  - Gitleaks (MIT) is pinned by version and SHA-256, and always runs with its default rules.
  - Positive controls run first, so a scanner that finds nothing fails.
  - Findings are redacted.
  - GitHub's secret scanning and push protection are on as well.
  - GitHub turns the Monday run off after 60 days without activity in this repository; the
    maintainer's audit, below, reports it.
- **Hooks.** The hooks in `.githooks/` check every commit and push on the maintainer's machine.
  They check content, path names, messages, ref names and identities against the rule packs and
  a denylist that never leaves that machine.
- **Audit.** The maintainer regularly audits every repository of the standard on GitHub, and
  checks what reached it, pull request texts and release notes included.
- **CI and releases.** The `ci` workflow runs the tests and checks the standard's copies, the
  privacy rules over the tree, the version, the changelog and the pull request. The `release`
  workflow builds, attests and drafts each release, and verifies it once it is published.
- **Dependencies.** Dependabot watches the ecosystems in `.github/dependabot.yml`, with security
  updates on.

If a secret is ever committed, rotate it first, then remove it from the history.
<!-- standard:end automated-checks -->
