# Copilot Chat Doctor

**English** | [简体中文](README.zh-CN.md)

[![tests](https://github.com/dongshunyao/vscode-copilot-chat-doctor/actions/workflows/test.yml/badge.svg)](https://github.com/dongshunyao/vscode-copilot-chat-doctor/actions/workflows/test.yml)

> **Scope:** GitHub Copilot Chat **inside Visual Studio Code** (Stable / Insiders / VSCodium). Not for Microsoft Copilot (Windows / Edge / M365), and not for GitHub Copilot in Visual Studio, JetBrains IDEs, Xcode, or the Copilot CLI — they store their chats differently.

A single-file PowerShell script that repairs VS Code GitHub Copilot chat sessions that **show up in the chat history list but silently refuse to open when clicked**. Since v1.1.0 it also repairs sessions that **open fine but can no longer be saved** ("Error serializing chat session for storage … error diffing at .inputState.mode") — the aftermath of headers this tool itself wrote before v1.1.0; see the FAQ.

- Works on Windows PowerShell 5.1 **and** PowerShell 7+ (Windows, macOS, Linux)
- Scans VS Code Stable, Insiders, and VSCodium automatically
- Safe by design: dry-run preview, automatic `.bak` backups, one-command undo
- Bilingual output (English / Simplified Chinese), auto-detected from your system language
- No dependencies, no installation — one script

```powershell
# 1. Preview only – changes nothing
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1 -DryRun

# 2. Repair (writes a .bak backup next to every file it touches)
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1

# 3. Restart VS Code, or run "Developer: Reload Window" — done.
```

> On PowerShell 7+, replace `powershell` with `pwsh`. Both work.

---

## The problem

Sometimes, a Copilot chat session ends up in this state: it is still listed in the **Chat: Show History** picker, but clicking it does **nothing** — no error, no chat, just a dead entry. The conversation looks lost.

It isn't. The chat content is still on disk. Since VS Code 1.109 (January 2026), each chat session is persisted as an append-only log file ([microsoft/vscode#286644](https://github.com/microsoft/vscode/pull/286644)):

```
%APPDATA%\Code\User\workspaceStorage\<workspace-hash>\chatSessions\<session-id>.jsonl
%APPDATA%\Code\User\globalStorage\emptyWindowChatSessions\<session-id>.jsonl
```

The **first line** of that file must be a `{"kind":0,...}` record holding the initial session state. Every later line is an incremental edit applied on top of it. Due to a VS Code bug ([microsoft/vscode#308730](https://github.com/microsoft/vscode/issues/308730), [vscode-copilot-release#14160](https://github.com/microsoft/vscode-copilot-release/issues/14160)), some session files lost that first line — and when VS Code fails to parse a session file, it logs the error internally and silently gives up ([`chatSessionStore.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/chatSessionStore.ts) swallows the failure and returns `undefined`). That is why the click does nothing.

Microsoft fixed one cause of the corruption in VS Code 1.117 ([microsoft/vscode#309292](https://github.com/microsoft/vscode/pull/309292), April 2026): a failed disk write used to leave the in-memory log convinced it had already written the initial record, so every later append went into a headerless file. But **already-corrupted files are never repaired by VS Code** — they simply stay unopenable — related corruption reports were still being fixed as late as June 2026 ([#319183](https://github.com/microsoft/vscode/pull/319183), [#322806](https://github.com/microsoft/vscode/pull/322806)), and fresh corruption can still be reproduced on current builds (see below). This tool exists for those files.

### Upstream status — last verified 2026-07-23

- The tracking issue [microsoft/vscode#308730](https://github.com/microsoft/vscode/issues/308730) is **still open**: assigned, but with no milestone and no linked fix.
- VS Code **1.128.1 through 1.130.0** all shipped without any chat-session storage fix. The on-disk format is unchanged, and the session schema version is still `3`.
- **The corruption still occurs on VS Code 1.129.1.** In my experience, it most often strikes when a chat is closed and VS Code is quit immediately afterward, before the session log is fully written.
- The save path has a defect of its own: the `inputState.mode` comparator in [`chatSessionOperationLog.ts`](https://github.com/microsoft/vscode/blob/1.130.0/src/vs/workbench/contrib/chat/common/model/chatSessionOperationLog.ts) — `(a, b) => a.id === b.id` — dereferences without a null guard (byte-identical in 1.129.1, 1.130.0 and `main`), so a stored session whose header lacks `inputState.mode` **opens but can never be saved again**. Headers synthesized by this tool ≤ 1.0.0 had exactly that shape; v1.1.0 writes the field and rebuilds the old headers (see the FAQ).
- Still **no other published tool** repairs the content of a corrupted session file (re-checked on GitHub and the wider web) — the fix otherwise continues to exist only as manual instructions inside the issues above.

## What the script does

1. **Locates** every chat session storage folder for VS Code Stable / Insiders / VSCodium: per-workspace sessions, empty-window sessions, and transferred sessions.
2. **Scans** each `*.jsonl` session file and flags three defect variants:
   - the first line is not a `kind:0` initialization record (the common case — the session will not open), or
   - the file starts with a stray UTF-8 BOM, which VS Code's JSON parser rejects (will not open), or
   - the first line is a valid header that lacks `inputState.mode` — the shape this tool itself synthesized before v1.1.0. The session **opens**, but every save fails (`error diffing at .inputState.mode`; an "Error serializing chat session for storage" dialog once per window, silent failures afterwards) and messages added after the repair are lost when the window closes.
3. **Repairs** each flagged file — after writing a `<file>.jsonl.bak` backup:
   - prepends a synthesized, minimal `kind:0` record carrying the correct session id (schema version 3 — the only version VS Code has ever written to this store; see below),
   - rewrites the file without the BOM, and/or
   - rebuilds a mode-less header with the current template, keeping the session id (from the file name) and the original `creationDate` — but **only** when the old header matches this tool's former template character for character; any other mode-less header is skipped and reported rather than rewritten.
   The existing chat content is copied behind the new header as a raw byte stream, preserved byte-for-byte; the header contains an **empty** message list, so the replay of the following lines rebuilds exactly your conversation.
4. **Validates** each repair candidate before replacing it: every line of the flagged file is streamed through a JSON parse (a file VS Code could not read anyway is never blindly "fixed"), and the repaired copy is built and checked in a temporary file which then replaces the original — an atomic replacement where the file system supports it. The original file is never modified in place.

Flagged files that are damaged beyond "missing header" — a `kind:0` record anywhere but a valid line-1 header, a line that is not valid JSON, or a record VS Code's JavaScript reader would not recognize (`kind` matched case-sensitively, a number among the known kinds 0–3, carrying the object `v` or array `k` its kind requires) — are deliberately **skipped and reported**, never guessed at. The same goes for storage locations whose healthy sessions use a schema version this tool does not know: they are reported and left alone instead of being "repaired" into a format the tool cannot vouch for.

Note the line-by-line checks run on repair candidates only. A file whose first line, BOM state and `inputState.mode` already check out is reported healthy without a full scan — so "healthy" means "free of the defects this tool repairs", not "guaranteed to open".

## Usage

**Requirements:** Windows PowerShell 5.1 (preinstalled on Windows 10/11) or [PowerShell 7+](https://github.com/PowerShell/PowerShell). No modules needed.

Download [`Repair-CopilotChatSession.ps1`](Repair-CopilotChatSession.ps1) (or clone the repo), close VS Code, then:

```powershell
# Preview
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1 -DryRun

# Repair
powershell -NoProfile -ExecutionPolicy Bypass -File .\Repair-CopilotChatSession.ps1
```

Then restart VS Code or run **Developer: Reload Window** from the Command Palette.

### Parameters

| Parameter                | Description                                                                                                                                                                                                                                                                                    |
|--------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `-DryRun`                | Report what would be repaired; modify nothing.                                                                                                                                                                                                                                                 |
| `-Language auto\|en\|zh` | Output language (`zh` = Simplified Chinese). Default `auto` (follows the system language settings).                                                                                                                                                                                            |
| `-NoBackup`              | Skip the `.bak` backups. Not recommended.                                                                                                                                                                                                                                                      |
| `-RestoreBackups`        | Undo: copy every `*.jsonl.bak` back over its session file (a snapshot of the current file is saved first).                                                                                                                                                                                     |
| `-Force`                 | Repair/restore even while VS Code is running. By default the script refuses to modify files when a VS Code process is detected.                                                                                                                                                                |
| `-Path <dir>[,<dir>]`    | Scan only the given folder(s) instead of auto-detecting. Each may be a `chatSessions`-style folder or a VS Code `User` data folder. For portable installs, custom `--user-data-dir`, or hosts where remote session data actually exists (sessions usually live on the local client — see FAQ). |

**Exit codes:** `0` = success (including "nothing to repair"); `1` = at least one repair/restore/scan step failed, or the run was refused because VS Code is running; `2` = no failures, but some files were skipped and need manual review. A `-DryRun` preview that only finds pending repairs still exits `0`.

### Safety model

- **Dry run first** if you want to see everything before it happens (`-DryRun`).
- **Refuses to race VS Code**: while a VS Code process is detected, repair and restore stop before touching anything (override with `-Force`) — concurrent writes by VS Code could otherwise be lost. A dry run is always allowed.
- **Backups by default**: before a file is modified, it is copied to `<name>.jsonl.bak`. An existing `.bak` is never overwritten, so the earliest state is always kept. A backup copy that fails is removed rather than left behind half-written, and a non-file squatting on the `.bak` path fails the repair instead of being trusted.
- **Undo**: `-RestoreBackups` puts every backup back, first saving the current file to a `*.pre-restore-<timestamp>.bak` snapshot, so messages added after a repair are never silently destroyed. Backups are also plain files — you can restore one by hand by renaming it.
- **Validate-then-swap writes**: the repaired copy is built as a temporary file next to the original, validated, and only then swapped in — an atomic replacement where the file system supports it, a guarded move otherwise. The original is not touched until its replacement is ready, so a crash or write failure never leaves a half-written session file.
- The script only ever touches `*.jsonl` files inside chat-session folders, and never deletes your session files or backups — the only things it removes are its own temporary files and failed half-written copies. Unreadable storage locations and unresolvable `-Path` entries are reported as scan failures, called out in the summary, and fail the run — never passed off as "0 sessions".
- **Output privacy**: the output includes storage paths, workspace names and a short title / first-message snippet for each repaired session so you can recognize them — redact before pasting into a public issue.

## How do I know I'm affected?

- A session is listed in the history picker, but clicking it does nothing.
- **Help → Toggle Developer Tools → Console** (or the window log) shows one of:
  - `Log file is missing an initial entry` (VS Code ≥ 1.117)
  - `Cannot read properties of undefined (reading 'requests')` / `(reading 'inputState')` (older builds)
  - `Malformed session data in <path>`
- Or (after an earlier repair) a dialog appears: **"Error serializing chat session for storage. The session will be lost if the window is closed."** with `TypeError: error diffing at .inputState.mode: Cannot read properties of undefined (reading 'id')` — that is the third defect. The dialog shows once per window; afterwards every save keeps failing silently.
- Or just run this script with `-DryRun` — it reports every broken session file, per storage location, without changing anything.

## Not your problem? Related tools

Different symptoms have different causes — and different (great) tools. This table is what I wish I had found when I started debugging:

| Symptom                                                      | Likely cause                                                         | Tool                                                                                                              |
|--------------------------------------------------------------|----------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------|
| Session **listed** in history, **click does nothing**        | Session file lost its `kind:0` first line, or has a stray BOM        | **[vscode-copilot-chat-doctor](https://github.com/dongshunyao/vscode-copilot-chat-doctor)** (this project)        |
| Session opens, but an **"Error serializing chat session for storage" dialog** appears and new messages vanish on close | Header lacks `inputState.mode` (e.g. repaired by this tool ≤ 1.0.0)   | **[vscode-copilot-chat-doctor](https://github.com/dongshunyao/vscode-copilot-chat-doctor)** (this project, ≥ 1.1.0) |
| History list is **empty** / sessions missing after an update | Corrupted `chat.ChatSessionStore.index` in `state.vscdb`             | [jeziellopes/vscdb-fix](https://github.com/jeziellopes/vscdb-fix)                                                 |
| History gone after **renaming/moving the project folder**    | Workspace-hash changed; sessions are orphaned in the old hash folder | [5a9awneh/Browse-CopilotChats](https://github.com/5a9awneh/Browse-CopilotChats)                                   |
| Session opens but is **stuck** ("responding" forever)        | Stale `lastResponseState` in `state.vscdb`                           | [djdefi/vscode-copilot-session-recovery](https://github.com/djdefi/vscode-copilot-session-recovery)               |
| Want to **export / migrate** chats to another machine        | Not a bug                                                            | [jjkavalam/vscode-github-copilot-chat-recovery](https://github.com/jjkavalam/vscode-github-copilot-chat-recovery) |

As far as I can tell, no other published tool repairs the *content* of a corrupted session `.jsonl` — the fix existed only as manual instructions buried in the GitHub issues above. That gap is why this project exists.

## How it works (the 5-minute version)

VS Code persists a chat session as an *object mutation log* ([`objectMutationLog.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/objectMutationLog.ts)) — one JSON record per line:

| `kind` | Meaning                                                      | Example                                                            |
|--------|--------------------------------------------------------------|--------------------------------------------------------------------|
| `0`    | Initial full object state — **valid only as the first line** | `{"kind":0,"v":{"version":3,"sessionId":"...","requests":[],...}}` |
| `1`    | Set a property at a key path                                 | `{"kind":1,"k":["customTitle"],"v":"My chat"}`                     |
| `2`    | Push into (or splice) an array at a key path                 | `{"kind":2,"k":["requests"],"v":[{...}]}`                          |
| `3`    | Delete a key                                                 | `{"kind":3,"k":["inputState","attachments"]}`                      |

To open a session, VS Code reads line 1 for the base state and replays every following line on top. No line 1 → nothing to replay onto → the load throws, the store catches and swallows it, and the history entry becomes a dead click.

The repair is therefore minimal: give the log a valid line 1 again. The synthesized record contains the right `sessionId` (from the file name), a `creationDate` (from the file's creation time), schema `version` 3, an empty `requests` list and a default `inputState` (no attachments, mode `agent` — VS Code's own default) — because your actual messages are all still sitting in the `kind:1`/`kind:2` lines below and are rebuilt by the replay. Nothing is invented, nothing is lost.

Three design notes, in case you're auditing the script:

- The header is **synthesized, never copied from another session**. Copying a healthy session's first line (a tempting shortcut) can leak that session's messages and title into the repaired one, because `kind:2` records *append* to whatever the base state contains.
- Only schema version `3` is supported — the only version VS Code has ever written to this store (per [`chatModel.ts`](https://github.com/microsoft/vscode/blob/1034bf7d3f02faedb7dc0c083fcb43079b3c71e7/src/vs/workbench/contrib/chat/common/model/chatModel.ts)). If your healthy sessions ever carry a different version number, the script reports it and refuses to repair that location, rather than synthesizing a header it cannot vouch for.
- The synthesized header **must include `inputState.mode`**. On every save, VS Code diffs the state it loaded from disk against the live state, and the `mode` comparator — `(a, b) => a.id === b.id` in [`chatSessionOperationLog.ts`](https://github.com/microsoft/vscode/blob/1.130.0/src/vs/workbench/contrib/chat/common/model/chatSessionOperationLog.ts) — reads `.id` without a null guard, the only comparator in that schema that doesn't. A header without `mode` therefore opens fine but makes **every save throw**. Headers written by this tool ≤ 1.0.0 lacked the field; ≥ 1.1.0 writes it and rebuilds the old headers — only when they match the former template character for character, so a header this tool did not create is never rewritten.

## FAQ

**Is this safe?**
The script modifies only chat-session `.jsonl` files, writes a backup first, validates the repaired copy before swapping it in, and can undo itself (`-RestoreBackups`). Worst case, a repaired session opens as an empty chat (e.g. when the original file was already empty) — the backup still holds the original bytes.

**Do I need to close VS Code first?**
Yes — and the script enforces it: while a VS Code process is detected, repair and restore refuse to run (a `-DryRun` preview is always allowed). VS Code may write the same session files concurrently, and one side's changes would be lost. If you know what you are doing (e.g. scanning a `-Path` copy that VS Code never touches), override with `-Force`. Note the process check is best-effort on macOS, where VS Code runs under a different process name — close it yourself there.

**Sessions still don't open after repairing?**
Then your files likely failed differently — check the table in [Not your problem?](#not-your-problem-related-tools) above, and the `[SKIPPED]` lines in the script output. Opening an issue with your (redacted) `.jsonl` first lines is welcome.

**VS Code shows "Error serializing chat session for storage … error diffing at .inputState.mode" after a repair?**
That session was repaired by version ≤ 1.0.0 of this tool, whose synthesized header lacked `inputState.mode` — VS Code's save path crashes on it. The dialog appears once per window; afterwards every save keeps failing silently, and messages added after the repair are lost when the window closes. Update to ≥ 1.1.0 and run the script again: it rebuilds that header in place (session id and original `creationDate` preserved, everything below the header byte-for-byte intact), and the session becomes saveable again.

**Will this still be needed in future VS Code versions?**
For now, yes. One corruption mechanism was fixed in VS Code 1.117 and more persistence bugs were patched through June 2026 — yet fresh corruption is still reproducible on 1.129.1 (typically: close a chat, quit VS Code right away). And a file corrupted at any point stays broken forever until repaired; VS Code never fixes them retroactively. The tracking issue ([#308730](https://github.com/microsoft/vscode/issues/308730)) was still open when last checked (2026-07-20).

**Can I reduce the odds of triggering the bug?**
Anecdotally: after closing a chat, give VS Code a moment before quitting, so the session log finishes writing. That matches the root cause Microsoft fixed (an interrupted write) — but it is a habit, not a guarantee, so keep this script around.

**Why PowerShell?**
The bug hits Windows users most, and PowerShell 5.1 is preinstalled there — zero dependencies to run. PowerShell 7 makes the same script work on macOS/Linux. Note that with classic Remote-SSH/WSL setups, chat sessions usually live on the **local** client machine, not on the remote host — scan a remote `~/.vscode-server` only when session files actually exist there.

**Why did my old fix script break on PowerShell 7?**
If you wrote your own fixer that used `System.Web.Script.Serialization.JavaScriptSerializer`: that class lives in .NET Framework's `System.Web.Extensions` assembly, which does not exist on the .NET (Core) runtime PowerShell 7 uses. This script uses `ConvertFrom-Json`, which works on both.

## Development

```powershell
# Run the test suite under both engines
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
```

The suite builds throwaway session fixtures in the system temp folder and asserts on repair, idempotency, backups, restore, language output and exit codes. It never touches real VS Code data.

**Note for contributors:** keep the `.ps1` files saved as **UTF-8 with BOM** — Windows PowerShell 5.1 misreads BOM-less UTF-8 as ANSI and garbles the Simplified Chinese strings.

## License

[Apache-2.0](LICENSE)

*This project is not affiliated with Microsoft, GitHub, or the VS Code team. "Visual Studio Code" and "GitHub Copilot" are trademarks of their respective owners.*

*Powered by Claude Fable 5. Reviewed by ChatGPT 5.6 Sol.*
