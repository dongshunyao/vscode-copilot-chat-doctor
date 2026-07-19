# Changelog

All notable changes to this project will be documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-07-20

Initial public release.

### Added
- Repair for the two documented corruption variants of VS Code Copilot chat
  session files (see microsoft/vscode#308730): a missing `{"kind":0,...}`
  initialization line, and a stray UTF-8 BOM at the start of the file.
- Safety toolkit: `-DryRun` preview, automatic `.bak` backups before every
  modification (opt out with `-NoBackup`), and transactional writes - the
  repaired copy is built and validated in a temporary file and then swapped
  in (an atomic replacement where the file system supports it), so the
  original file is never modified in place. The restore path uses the same
  build-then-swap replacement. A backup copy that fails is removed rather
  than left behind half-written, and a non-file squatting on the `.bak`
  path fails the repair instead of being trusted.
- VS Code process gate: repair and restore refuse to run while a VS Code
  process is detected, because concurrent writes by VS Code could be lost;
  `-DryRun` is always allowed, and `-Force` overrides the gate.
- `-RestoreBackups` to undo all repairs; before overwriting, the current
  file is saved to a unique `*.pre-restore-<timestamp>.bak` snapshot, so
  messages added after a repair are never silently destroyed. Backup files
  are kept after restoring.
- Streaming repairs: session files are validated line by line, and the
  existing content is copied behind the synthesized header as a raw byte
  stream - memory stays flat even for very large sessions, and the existing
  bytes are preserved exactly.
- Damage guard: every non-empty line must parse as JSON and be a record
  shape VS Code's JavaScript reader recognizes - `kind` matched
  case-sensitively, a JSON number among the known kinds 0-3, carrying the
  object `v` (kind 0) or array `k` (kinds 1-3) its kind requires - and a
  `kind:0` record anywhere but a valid line-1 header is a structural
  anomaly. Such files are skipped and reported, never guessed at. The check
  is deliberately one level deep: key-path contents, push indexes and
  replayability are not simulated. These line-by-line checks run on repair
  candidates; a file whose first line and BOM state check out is reported
  healthy without a full scan.
- Known-schema guard: only session schema version 3 (the only version
  VS Code has ever written to this store) is repaired. A location whose
  healthy sessions carry a different version is reported and left alone
  instead of being "repaired" into a format the tool cannot vouch for.
- Leak-safe header synthesis: the repair record is always built from scratch
  with an empty `requests` array — never copied from another session, whose
  messages and title could otherwise bleed into the repaired chat.
- Bilingual output (English / Simplified Chinese) via `-Language auto|en|zh`,
  defaulting to the system language settings (both the UI culture and the
  regional format are consulted, because .NET Framework can report an
  English UI culture on Chinese Windows); bilingual comments and `Get-Help`
  documentation throughout the source.
- Cross-platform support: Windows PowerShell 5.1 and PowerShell 7+ on
  Windows / macOS / Linux, with `~/.vscode-server` scanned on hosts where
  server-side session data actually exists.
- Automatic discovery of VS Code Stable / Insiders / VSCodium storage
  locations: per-workspace sessions, empty-window sessions and transferred
  sessions; `-Path` to scan portable installs or custom `--user-data-dir`
  locations exclusively.
- Meaningful exit codes so automation can tell "all healthy" apart from
  "nothing repairable": `0` = clean, `1` = failures (or the run was refused
  because VS Code is running), `2` = no failures but some files were skipped
  and need manual review. Unreadable storage locations and unresolvable
  `-Path` entries are reported as scan failures, called out in the summary
  and reflected in the exit code instead of being passed off as
  "0 sessions" (enumeration goes through .NET APIs directly, because
  PowerShell 7's Get-ChildItem can swallow permission errors silently).
  Chat titles shown in the console are stripped of control characters.
- Self-contained bilingual test suite (`tests/Invoke-Tests.ps1`,
  88 assertions) whose fixtures mirror what VS Code actually writes
  (canonical key order, LF endings, UTF-8 without BOM); runs identically
  under both PowerShell engines and never touches real VS Code data.
- GitHub Actions workflow running the suite on Windows (both engines),
  Ubuntu, and macOS, plus UTF-8 BOM and syntax checks.
