# Security policy

Use the launcher only on a single-user PC you trust; [Who it is for](README.md#who-it-is-for)
says what else it assumes.

<!-- standard:begin reporting -->
## Reporting a vulnerability

Report a vulnerability through GitHub's private vulnerability reporting: the **Security** tab,
then **Report a vulnerability**. Do not open a public issue.
<!-- standard:end reporting -->

Never paste tokens, keys or logs that contain them into issues, pull requests, reports or commits.

## Network

- Open WebUI, ComfyUI, the image gate and mcpo listen on `127.0.0.1` only. The launcher drops
  flags such as `--listen`, `--enable-manager` and `--enable-cors-header` from `ComfyUI.Args`,
  which would open ComfyUI beyond this PC.
- Ollama is the exception; [What it runs](docs/services.md#what-it-runs) says which address it
  gets, how it is checked and what to do when it listens beyond loopback.
- On Linux, `install` unpacks uv, Ollama and Node.js only when the SHA-256 pinned in
  `config/defaults.psd1` matches.
- Any program on this PC can reach these ports. Ollama and ComfyUI have no sign-in, so never
  expose the ports beyond the machine. [The image gate](docs/services.md#the-image-gate) says
  which requests from web pages the gate refuses.

## Open WebUI

- Sign-in: see [Signing in](docs/settings.md#signing-in).
- `CORS_ALLOW_ORIGIN` names only its own two local addresses, and follows `Ports.OpenWebUI` only.
- `ENV` is `prod`, so Open WebUI does not serve `/docs` and `/openapi.json` at all.
- `CONTENT_SECURITY_POLICY` lets the page, and the HTML artifacts it renders from answers, load
  nothing from other hosts: `default-src`, `connect-src` and `form-action` are `'self'`, and
  `object-src` is `'none'`. Scripts keep `'unsafe-inline'` and `'unsafe-eval'`, which the UI needs.
- `DEFAULT_INTERFACE_SETTINGS` is `{"detectArtifacts":false,"iframeSandboxAllowScripts":false}`.
  So HTML in an answer opens as an artifact only on request and runs no scripts. Each account can
  change this under *Settings > Interface*.
- Off: web search, code execution, the code interpreter, community sharing, pip installs from
  tool front matter, and the update check.
- Apart from `CORS_ALLOW_ORIGIN`, these values are defaults: the launcher sets `ENABLE_SIGNUP`,
  and `config\defaults.psd1` holds the rest. `OpenWebUI.Env` can change them; keep them.

## File tools

[File tools](docs/file-tools.md) says why they are read-only, which folders `start` refuses to
serve, and their limits, the API key in `files.key` among them. Two more points matter here:

- The server checks a path, then reads or lists it (GHSA-p9cv-8g75-4xcg and GHSA-rq2p-q7c4-6g27,
  fixed by 2.4.1). On Windows a program that writes in the folder can swap a subfolder for a link
  in between. On any system, a file it moves or links into the folder is then in reach. So keep
  the folder one that only you write to.
- Since 2.4.0 the files server can also serve HTTP on a port. The launcher never turns that on,
  so the server talks only to mcpo and opens no port. Its HTTP code still loads at every start,
  with the packages `@modelcontextprotocol/node`, `@hono/node-server` and `hono`.

## Environment of the other services

Open WebUI, ComfyUI, the image gate, mcpo and the files server inherit only an allow-list of
environment variables ([The services' environment](docs/settings.md#the-services-environment)).
It keeps a secret in another variable, such as `AWS_SECRET_ACCESS_KEY`, from Open WebUI and its
tools and functions, so a tool that reads its environment cannot reveal it. Two limits:

- The allow-lists cover only the environment. Code inside a service runs as your Windows user.
  It can still read your user variables in the registry (`HKCU\Environment`) and the files of
  your account, such as hf's token file and `files.key`.
- The Ollama app, and on Linux the `ollama serve` that the launcher runs, get no allow-list.
  When the launcher starts the app, itself or through `ollama list`, the app and its server
  inherit the whole environment of that window, until the app quits. An app that already ran keeps the environment it started with.
  [The Ollama app](docs/services.md#the-ollama-app) says when `local-ai stop` quits it.

## Secrets

- Nothing secret is stored in this repository. `hf download` reads `HF_TOKEN` from the
  environment or from hf's own token file; the launcher never puts it on a command line.
- Open WebUI's signing key `.webui_secret_key` and its database `webui.db` live in its data
  folder; [Where data lives](docs/reference.md#where-data-lives) lists every location.
- `%LOCALAPPDATA%\local-ai\backups`, on Linux `~/.local/share/local-ai/backups`, holds copies of
  `webui.db` and `.webui_secret_key`: those that `update` and `install` make, and the data a
  rollback moves aside. Treat that folder as secret. `uninstall -RemoveData` deletes it.
- `.gitignore` blocks `.env` files but `.env.example`, `webui.db` with its `-wal`, `-shm` and
  `-journal` files, `.webui_secret_key` and `files.key`, should a data folder land here.

The packaged-app check in [Where to run it](docs/install.md#where-to-run-it) keeps the launcher's
files out of an app's private store. It is not a security control.

## Launcher updates

`local-ai update` and the check that `start` runs trust the releases of `Launcher.Repo`
(`Ochsyp/local-ai-launcher` by default). `install.ps1` always installs those of
`Ochsyp/local-ai-launcher`. [The launcher](docs/updates.md#the-launcher) lists what they check
before they install a release. That trust rests on these points:

- They ask GitHub's API at `api.github.com` and download the zip, both over HTTPS, and .NET
  checks the server's certificate.
- The zip must hold one folder whose files match its manifest `local-ai-release.json`, with no
  file more, and no entry may land outside that folder. The
  [release contract](https://github.com/Ochsyp/local-ai-launcher/blob/main/docs/release-contract.md#limits)
  sets the zip's other limits.
- Nothing is signed with Authenticode, and the launcher does not check the build provenance
  attestation; `gh attestation verify` checks it by hand. So the checks catch a damaged download
  or a changed release, but not someone who can publish releases in that repository. Whoever
  controls it controls the code the launcher runs.
- A `Launcher.Repo` that names another repository trusts whoever publishes its releases in the
  same way, and `status` points it out. So treat `settings.psd1` like the launcher's code.
- An installed version never changes; `status` checks its files against its manifest. `local-ai.cmd`
  runs it with the execution policy `RemoteSigned`, after the check unblocked its files.
- `install.ps1` checks a release with a copy of those functions. Its one-liner runs it unchecked:
  [The one-line install](docs/install.md#the-one-line-install) says what that trusts, and how to check first.

**The working folder.** The `local-ai.cmd` in `%LOCALAPPDATA%\Programs\local-ai-launcher` runs
only from that folder:

- When `cmd.exe` finds it through the Path under a quoted name such as `"local-ai"`, it names
  the working folder as the file's own. The file then refuses, so it never runs a version that
  another folder holds.
- That does not cover a `local-ai.cmd` in the working folder itself. Unless
  `NoDefaultCurrentDirectoryInExePath` is set, `cmd.exe` runs that one before the one on the
  Path, with or without quotes. So in a folder you do not trust, run `local-ai` from PowerShell,
  which runs no command from the working folder, or run it by its full path.

## Releases

[Releases](docs/install.md#releases) lists a release's three files, how they are built, and the
commands that check them.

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
  privacy rules over the tree, the version, the changelog and the pull request. Unless
  `.github/standard.conf` sets `RELEASE_KIND=legacy`, the `release` workflow builds, attests and
  drafts each release, and verifies it once it is published.
- **Dependencies.** Dependabot watches the ecosystems in `.github/dependabot.yml`, with security
  updates on.

If a secret is ever committed, rotate it first, then remove it from the history.
<!-- standard:end automated-checks -->
