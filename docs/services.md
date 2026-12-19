# What runs, and how

This page says which services the launcher runs and how they work together:

- [What it runs](#what-it-runs): the services, their addresses, and how they talk.
- [The Ollama app](#the-ollama-app): when the launcher starts and quits it.
- [Images](#images), [the image gate](#the-image-gate) and the [page file](#page-file).
- [The model list and tools in chats](#the-model-list-and-tools-in-chats).
- [Using local-chat from coding tools](#using-local-chat-from-coding-tools).

## What it runs

| Service | Address | Runs when |
|---|---|---|
| Ollama | `http://127.0.0.1:11434` | always |
| Open WebUI 0.12.4 | `http://127.0.0.1:8080` | always |
| ComfyUI v0.42.5 | `http://127.0.0.1:8188` | with `Images.Enabled` |
| Image gate (`src\image_gate.py`) | `http://127.0.0.1:8190` | see [The image gate](#the-image-gate) |
| File tools (mcpo and the files server) | `http://127.0.0.1:8189` | with `Files.Root` |

```mermaid
flowchart LR
  B["Browser"] --> W["Open WebUI"]
  W -->|chat| O["Ollama"]
  W -->|images| G["Image gate"]
  G -->|unload local-chat| O
  G --> C["ComfyUI"]
  W -->|file tools| M["mcpo"]
  M -->|stdio| F["Files server<br>--read-only"]
  T["Coding tool"] -->|"/v1"| O
```

1. The browser talks to Open WebUI, and Open WebUI sends chats to Ollama.
2. Open WebUI sends images to the image gate, which unloads `local-chat` from Ollama and then
   forwards each image to ComfyUI. Without the gate, Open WebUI talks to ComfyUI directly.
3. With the file tools on, Open WebUI calls mcpo, which runs the files server and talks to it
   over stdio, not over a port.
4. A coding tool talks to Ollama's `/v1` endpoint directly.

**Ollama's address.** Ollama is the exception to the loopback addresses. On Windows the Ollama
app chooses its own bind address, and the launcher never sets `OLLAMA_HOST` there. On Linux the
`ollama serve` that the launcher runs gets `OLLAMA_HOST` set to the loopback address and port of
`Ollama.Url`. `install`, `start` and `status` warn when Ollama listens beyond loopback. If that
happens on Windows:

1. turn off *Expose Ollama to the network* in the Ollama app's settings;
2. make sure `OLLAMA_HOST` is unset or names `127.0.0.1`;
3. then quit and restart the app.

On Linux the warning is about an Ollama the launcher did not start, such as a system service
whose `OLLAMA_HOST` names `0.0.0.0`. Set that service's `OLLAMA_HOST` to `127.0.0.1`, or remove
it, and restart the service.

## The Ollama app

This section is about Windows. On Linux there is no app; [On Linux](../README.md#on-linux) in
the README says when the launcher runs `ollama serve` instead.

On Windows the launcher never runs `ollama serve`. When Ollama does not answer, `install`, `start`,
`update` and `uninstall` start the Ollama app hidden, as the `ollama` program does:
`ollama app.exe --hide --fast-startup` from the folder of `ollama.exe`. When the app is not
there, they run `ollama list` instead. They start nothing and only wait in these cases:

- while Ollama's installer runs;
- when `Ollama.Url` names another computer;
- while another program holds its port.

The launcher records in `state.json` an Ollama app that it started, and `local-ai stop` quits
that app again. This includes:

- the app Ollama's installer starts when `install` installs Ollama;
- the one it starts again when `update -Tools` upgrades an app the launcher started.

`stop` leaves these Ollama apps running:

- An Ollama that already ran.
- An app started through `ollama list`, or one the launcher cannot tell apart from another app.
  The launcher does not record such an app, and says so.
- An app the launcher started, in these cases; `stop` then says so:
  - another program has a model loaded in it or is still connected to it, such as a coding tool
    on the `/v1` endpoint;
  - the Ollama window is open;
  - it runs in another Windows session, whose windows `stop` cannot see.

**Another Ollama server.** To point `Ollama.Url` at another server, set `OLLAMA_HOST` to the same
server too. Then run `local-ai stop` in a new window before `start` or `update`.

- Until then `status` names the app the launcher recorded for the old server, and `stop` quits
  it.
- Any `start`, including the one `update` runs for its check, makes the launcher forget that
  app. The app then keeps running until you quit it from its tray icon.

## Images

With `Images.Enabled`, `install` sets up images:

- it clones ComfyUI into `ComfyUI.Dir` with its own uv environment, on a uv-managed Python 3.13,
  and the CUDA build of PyTorch;
- it downloads the SDXL checkpoint `DreamShaperXL_Lightning.safetensors` at a pinned revision
  and checks its SHA-256.

Open WebUI's image button then renders 1024x1024 images in 6 steps through ComfyUI.

To see that images render on the graphics card, read `comfyui.log` in the logs folder; see
[Logs](reference.md#logs). At its start ComfyUI writes `Device: cuda:0` with the card's name.
After each image it writes `Prompt executed in` and the seconds, about 8 on the test GPU. The
memory list of `nvidia-smi` proves nothing here: right after an image, `local-chat` is back on
the card and the image model is gone, as [The image gate](#the-image-gate) says.

- ComfyUI runs with its core nodes only and with `--offline`. For the flags the launcher drops,
  see [Network](../SECURITY.md#network) in SECURITY.md.
- The image gate runs on ComfyUI's `.venv` too.
- `install` keeps a `.venv` that it finds in place, unless it runs on the Microsoft Store
  Python, whose launches can fail or hang until Windows restarts. `install`, `start` and
  `update` stop on such a venv, and `status` reports it. Their message says: run `local-ai stop`,
  delete the `.venv`, then run `local-ai install`, which makes a new one with the same pins.
- Images are on only for a `start` that launches ComfyUI. Otherwise the image button is off.
- Image editing is off, because no editing workflow is set up.
- The workflow ends in a preview node, which ComfyUI keeps only in its temp folder until its
  next start.

On Linux, `install` installs neither `git` nor the NVIDIA driver; the README's
[On Linux](../README.md#on-linux) lists what images need. The pinned PyTorch build for CUDA 13.0
brings NVIDIA's CUDA libraries, cuDNN and NCCL as packages of their own, at the versions that
PyTorch pins. That makes ComfyUI's environment larger than on Windows; the README gives the disk
space.

CUDA 13.0 needs the NVIDIA driver 580 or newer. Before `install` puts PyTorch in, it asks
`nvidia-smi` for the driver version and stops the image step when the driver is older; chat
still works.

### The image gate

An image is slow while `local-chat` holds the GPU's memory. So Open WebUI sends images to the
image gate instead of to ComfyUI when all of these hold:

- ComfyUI runs;
- `Images.UnloadChat` is on (`Images = @{ UnloadChat = $false }` in `settings.psd1` turns the gate off);
- Ollama is on a loopback address.

Otherwise Open WebUI talks to ComfyUI directly and no gate runs. Before each image, the gate
unloads `local-chat` from Ollama and waits until Ollama no longer lists it. Then it forwards the
image to ComfyUI.

- On the test GPU: about 8 s per image instead of 32 to 38 s.
- Open WebUI's reply to the image message reloads `local-chat` at once, which takes 7 to 10 s.
  Open WebUI makes the image inside the chat request, then has the model say that it is shown.
  A coding-tool request after an image reloads it too.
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

## The model list and tools in chats

Open WebUI lists only `local-chat`, because the launcher sets `OLLAMA_API_CONFIGS` to that
model. Your other Ollama models stay hidden there. To list them all, set
`OLLAMA_API_CONFIGS` to `''`: `OpenWebUI = @{ Env = @{ OLLAMA_API_CONFIGS = '' } }` in
`settings.psd1`.

With the file tools on, every new chat starts with **Workspace files** selected. A model saved
in *Workspace > Models* keeps the tools it was saved with instead, so turn on **Workspace
files** there. To change Open WebUI's built-in tools for every model, set
`DEFAULT_MODEL_METADATA` in `OpenWebUI.Env`, for example to `'{"builtinTools":{"notes":false}}'`.

## Using local-chat from coding tools

Ollama serves an OpenAI-compatible API at `http://127.0.0.1:11434/v1`. Use the model name
`local-chat`. Ollama answers one request at a time, so a coding tool and a chat wait for each
other.

To point Qwen Code at it:

```text
ollama launch qwen --model local-chat --config --yes
```
