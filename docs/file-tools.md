# File tools

The file tools let the chat model read one folder that you choose. This page says:

- [how to turn them on](#turn-them-on), and what they offer;
- [why they are read-only](#read-only);
- [which folders `start` refuses to serve](#the-folder-check);
- [when `start` restarts them](#restarts);
- [their limits](#limits). [File tools](../SECURITY.md#file-tools) in SECURITY.md adds two more points.

## Turn them on

1. Create a dedicated folder that only you write to and that holds nothing secret. A short
   path such as `C:\AI-Files` works best, on Linux one such as `~/AI-Files`.
2. Set `Files.Root` to it in `settings.psd1`: `Files = @{ Root = 'C:\AI-Files' }`, on Linux
   `Files = @{ Root = '%HOME%/AI-Files' }`.
   [How settings work](settings.md#how-settings-work) says how to make that file.
3. Run `local-ai install`. It installs Node.js, for which Windows asks for administrator
   approval, and mcpo 0.0.20 and
   `@modelcontextprotocol/server-filesystem` 2.4.3 from the lockfile in `config\files-server`,
   and creates the key file. On Linux it downloads the pinned Node.js into
   `~/.local/share/local-ai/tools` instead, without root, and checks its SHA-256.
4. Run `local-ai start`.

Open WebUI offers them as **Workspace files**: `read_text_file`, `list_directory`,
`search_files`, `get_file_info` and `list_allowed_directories`. Only the admin account gets the
tools.

## Read-only

The tools are read-only, for two reasons:

- The launcher starts the files server with `--read-only`, so it offers only the tools the server
  marks read-only, also in a later release.
- mcpo also hides every write tool, `append_file` and `copy_file` among them. The settings check
  refuses a `Files.DisabledTools` that leaves one out.

## The folder check

The settings check already refuses a `Files.Root` that is not a full path on a drive letter. Each
`start` checks the folder first. It leaves the file tools off, with a warning, when `Files.Root`:

- is a drive root, or is not an existing folder;
- is `%USERPROFILE%` or a folder above it;
- is a link (a junction or symbolic link), or has one on its path;
- has a name on its path that the files server refuses: a Windows device name, such as `aux` or
  `con.txt`, or a name ending in a dot or a space;
- is inside, or contains, `%LOCALAPPDATA%\local-ai`, this repository, uv's tool folder,
  `OpenWebUI.DataDir` or `ComfyUI.Dir`;
- holds a file or folder whose name matches `Files.DenyPatterns`, such as `.env`, `*.key`,
  `*secret*`, `.git` or `.ssh`;
- holds a hard link to a file that also has a name outside it, as a `.venv` that uv made does;
- holds a folder this account cannot list, a file it cannot open to count its names, or more
  than 100000 entries.

On Linux the same check runs with these differences:

- `Files.Root` must be a full path that starts with `/`, and must not be `/`;
- your home folder takes the place of `%USERPROFILE%`, and `~/.local/share/local-ai` that of
  `%LOCALAPPDATA%\local-ai`;
- a symbolic link on its path counts as a link;
- it must hold no mount point, since a file system or folder mounted inside it is no link the
  files server could refuse;
- paths compare with case, and no name is refused as a device name.

The check does not follow links inside the folder. The files server refuses those that lead
outside it, and on Windows its listing tools refuse any link on the path (see the
[limits](#limits)). Files added while mcpo runs are not checked. `status` shows the result under
**File tools folder** (see [What status checks](reference.md#what-status-checks)).

## Restarts

`start` restarts a running mcpo, and says so, when its settings changed, such as `Files.Root`,
or when `install` replaced the files server. The change then applies in that start. A file-tool
call running at that moment fails; ask again.

Open WebUI keeps running through that restart and still holds the old address or key; after a
new `Ports.Files` or `files.key`, run `local-ai stop`, then `local-ai start`.

## Limits

- The model may quote any file in the folder.
- **Names the server refuses.** On Windows the files server refuses a path that:
  - names an NTFS alternate data stream, such as `file.txt:Zone.Identifier`;
  - has a part which is a device name, such as `NUL` or `aux.txt`, or ends in a dot or a space.

  `list_directory` still shows such names, and `search_files` skips them without a word.
- **Links.** On Windows the listing tools, such as `list_directory` and `search_files`, refuse a
  folder with a junction or a symbolic link on its path, even one inside the folder. They say
  "a directory on the path changed during the operation".
- It cannot read a file in a folder whose path is longer than 258 characters, since Windows does
  not let it enter such a folder. `list_directory` and `search_files` still show the file.
- `read_text_file` returns a whole file unless the model asks for its head or tail. A text file
  of about 300 KB overflows `local-chat`'s context and leaves the answer unusable.
- **Searches.** `search_files` stops with an error:
  - once it has visited more entries than the check of `start` allows, as in a folder that grew
    since;
  - when one folder takes more than 15 s to answer.

  A narrower path or exclude patterns get past that. After its results it names the folders it
  could not read. A plain name among its exclude patterns, such as `node_modules`, leaves out
  that folder at any depth.
- **The API key.** The mcpo API key lives in `files.key` (see
  [Where data lives](reference.md#where-data-lives)), which only your account may open; on
  Linux it has mode 600.
  - mcpo 0.0.20 takes the key only on its command line, so other programs that run as the same
    user can read it there, as they can in Open WebUI's `TOOL_SERVER_CONNECTIONS`.
  - Open WebUI gets `NO_PROXY` with `127.0.0.1`, `localhost` and `::1` added, so no proxy sees
    the key or the files the tools read.
