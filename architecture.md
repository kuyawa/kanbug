# Kanbug Architecture

Status: accepted for v1  
Date: 2026-12-26

## 1. Purpose

Kanbug is a local bug and work tracker for software projects that are being worked on by AI agents. Its data is meant to be written by those agents through the harness and presented to a human as a live Kanban board.

The app is strictly a **read-only presentation layer and history record**:

- Humans cannot edit tasks, move cards, answer questions, or change task metadata in the app.
- AI agents write through the `kanbug` command-line interface. They do not write SQLite files directly.
- Questions and answers take place in the harness. Kanbug records them and displays them with their task.
- There is one SQLite database per project. The database is the single source of truth.

Kanbug dogfoods itself. The `Kanbug` project's database is in Kanbug's Application Support container (key prefix `KAN`).

## 2. System shape

```text
                        ┌─────────────────────┐
  harness / AI agent ──▶│  kanbug CLI writer  │
                        └──────────┬──────────┘
                                   │ SQLite transaction
                                   ▼
   ~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/
       Kanbug/Projects/<project-slug>-<uuid8>/kanbug.sqlite (WAL)
                                   ▲
                                   │ read-only snapshot queries
                        ┌──────────┴──────────┐
                        │    Kanbug.app       │
                        │ SwiftUI / AppKit    │
                        └─────────────────────┘

  after every committed mutation:
  CLI ──▶ notify_post("net.kuyawa.kanbug.project.<uuid>.changed")
                              │
                              ▼
                          Kanbug.app reloads that project

  after a new database is initialized:
  CLI init ──▶ notify_post("net.kuyawa.kanbug.projects.changed")
                              │
                              ▼
                          Kanbug.app rescans Projects and adds the project
```

There is no server, network API, MCP dependency, database shared between projects, or task data in Markdown files.

The main components are:

- **KanbugCore** — a Swift library containing the SQLite schema, models, read queries, validated write operations, path conventions, and Darwin notification helpers.
- **`kanbug` CLI** — the only supported writer, built on `KanbugCore`. It is also embedded in the app at `Contents/Helpers/kanbug` so the app's notarization ticket covers the writer used by agents.
- **Kanbug.app** — a SwiftUI/AppKit macOS app built on the same core. It opens every task database with `SQLITE_OPEN_READONLY`.

## 3. Storage and project ownership

### 3.1 One database per project

Every project has one SQLite database, and all of them live together in Kanbug's sandbox container Application Support directory:

```text
~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/
└── Kanbug/
    └── Projects/
        ├── <project-slug>-<uuid8-1>/
        │   └── kanbug.sqlite
        └── <project-slug>-<uuid8-2>/
            └── kanbug.sqlite
```

SQLite's WAL-mode sidecars, `kanbug.sqlite-wal` and `kanbug.sqlite-shm`, sit beside the database. The writer sets `SQLITE_FCNTL_PERSIST_WAL`, so the sidecars remain after the last writer connection closes. The sandboxed, read-only app needs those readable sidecars to open a WAL database. They are live database companions, not separate data sources; do not delete them while the database is in use.

A database contains:

- one project identity, with its UUID, project name, task key prefix, and recorded project-folder path;
- the project's tasks, questions, answers, and append-only event history.

The database is not stored in `/Applications/Kanbug.app` and not in the project folder. The project folder is only a reference recorded in the database; it can move without moving the database. All databases share one parent folder so a backup can include all of them, but there is no cross-project transaction and no central project table. Cross-project views are assembled by the app from the per-project read snapshots.

The app discovers projects by listing `<Projects>/*/kanbug.sqlite`; there is no sidebar registry, Add Project control, folder chooser, security-scoped bookmark, or user-selected-file entitlement. Every database found there appears in the sidebar. The app never creates, edits, moves, or deletes task records or database files.

### 3.2 Initialization, project paths, and movement

`kanbug init --project <folder>` uses the canonical project folder path. If a database already records that path, init validates it and is idempotent; otherwise it creates a new `Projects/<project-slug>-<uuid8>/kanbug.sqlite` and records the folder path in `meta.project_path`. The directory name is the display name reduced to lowercase Unicode alphanumerics (with diacritics folded, at most 48 characters), a hyphen, and the first eight hex characters of the UUID—so “Lumen Notes” becomes `lumennotes-e0d43dfb`. If the name has no alphanumerics the slug is `project`. It never overwrites data. `--name` sets the display name (default: the folder name); `--prefix` sets the task key prefix (default: a sanitized form of the project name; `KAN` for this repository). The prefix is uppercase ASCII letters/digits, 1–6 characters, and is fixed after initialization.

`kanbug projects [--json]` lists the discovered databases with each project's folder, UUID, whether that folder exists, and database path. `--project` accepts a project folder path, project name, or project UUID. Without it, normal commands match the current folder and its ancestors against the recorded project paths. Project names are only selectors; a duplicate name requires the UUID.

`kanbug --project <name-or-uuid> set-path <new-folder> [--name <new-name>]` is the approved relink operation after a person confirms that a moved or renamed source folder belongs to a database. It requires the new folder to exist and rejects a path already recorded by another project. With `--name`, it updates both `meta.project_name` and `meta.project_path`, and renames the database directory from its old slug to `<new-slug>-<same uuid8>`. It keeps the UUID, key prefix, task keys, and task data unchanged, and posts the project-list notification so the app rescans. `init` must not be used to repair a moved project because it would create a new, empty database.

If a current folder does not match a project, the agent inspects `projects --json` for dangling databases (`projectPathExists: false`). It checks only the recorded path and the immediate children of its parent directory for a possible renamed sibling; it does not search the rest of the disk, use Spotlight, or inspect the Trash. With no dangling record it runs `init` normally. With dangling records it asks the human whether the folder was renamed/moved to a sibling, moved out of scope, or deleted and waits for the answer; the agent never guesses from a name or path. If the human confirms a new location, the agent asks for the new project name and only then runs `set-path --name`. If the human confirms deletion and asks to remove the database and sidebar item, the agent runs `delete-project --confirm`. If the human says no candidate belongs to the current folder, it is initialized as a new project and the dangling records are left untouched. AGENTS.md contains this protocol.

`kanbug --project <uuid> delete-project --confirm` permanently removes a dangling project's database directory after explicit human approval. It refuses active projects whose recorded source folder still exists and refuses paths outside the Projects directory. The directory removal includes the database and WAL sidecars; the project-list notification makes the sidebar item disappear.

`kanbug migrate-directory-names` is the one-time upgrade from the old bare-UUID directories to the readable slug-uuid8 layout. It renames only legacy directories, leaves metadata and task data unchanged, rolls back completed renames if a later rename fails, and posts the project-list notification.

The app does not initialize or migrate databases. If the Projects directory is empty it shows an empty state. If a recorded project folder is missing or is not a directory, selecting that project shows a centered **Project folder not found** message instead of the board/list, and disables both toolbar groups until a valid project is selected. The app leaves the database and reference untouched; the agent repairs it through the CLI. The existence check uses filesystem metadata only; the app does not open the project folder.

### 3.3 SQLite configuration

Writer connections use:

- `PRAGMA journal_mode=WAL` at initialization;
- `PRAGMA foreign_keys=ON` on every connection;
- `PRAGMA busy_timeout=5000` on every connection;
- short `BEGIN IMMEDIATE` write transactions;
- `PRAGMA user_version=1` for schema version 1.
- `SQLITE_FCNTL_PERSIST_WAL` so readable `-wal` and `-shm` sidecars survive after the writer closes.

The sandboxed app opens each database through `sqlite3_open_v2` in read-only mode. It also uses a busy timeout and a short read transaction so a single refresh sees one consistent committed snapshot. It never runs a write statement or a schema migration. Because the databases are in its own container, the sandbox does not make them read-only; the app's read-only opening and lack of editing code are the guarantee. SQLite still needs the WAL sidecar files for read coordination; a read-only SQLite connection can read them when they exist and the writer keeps them present.

Schema versions are checked at both ends. A newer database than the reader understands is an explicit "database requires a newer version" state, not an excuse to alter it. Migrations belong to the CLI writer and run in a transaction.

### 3.4 Backup and portability

All databases are under the one `Kanbug/Projects` directory, so a user backup can include that whole directory. Because each database is the history record, a backup should be taken using SQLite's backup API or a clean snapshot, not by copying a live WAL database byte for byte; its WAL sidecars are part of the live database. A backup database that lacks sidecars must be opened once by the CLI writer so it can establish persistent WAL before the sandboxed app can read it. If a backup is restored on a machine where project folders are in different places, an agent can update them with `projects --json` and `set-path`. An export command is not required for v1.

## 4. Data model

Schema version 1 uses five tables. Timestamps are UTC ISO-8601 strings. Every `id` is an autoincrementing integer and is never reused.

### 4.1 `meta`

Key/value project metadata:

| Key | Meaning |
|---|---|
| `project_uuid` | Stable random UUID used in the Darwin notification name |
| `project_name` | Display name |
| `key_prefix` | Task key prefix, for example `KAN` |
| `created_at` | Initialization time |
| `project_path` | Canonical path of the project folder; a reference only, not the database location |

### 4.2 `tasks`

| Column | Definition |
|---|---|
| `id` | Integer primary key |
| `kind` | `bug`, `feature`, or `chore`; default `chore` |
| `title` | Required non-empty text |
| `status` | One of the six workflow states below |
| `release` | Optional `v1` or `v2` target |
| `priority` | `critical`, `high`, `normal`, or `low`; default `normal` |
| `body` | Optional Markdown prose: repro, expected/actual, notes, acceptance details |
| `created_at`, `updated_at` | UTC timestamps |
| `completed_at` | Set when the task enters `done`; cleared on reopen |

The user-facing task key is `<key_prefix>-<id>` (for example `KAN-14`). It is derived, not stored and not editable. An issue keeps its ID and kind through every status change and reopen.

`release` is planning metadata, not workflow state. A planned v2 feature can be in `todo` with `release=v2`. `deferred` means the task was deliberately parked. They must not be conflated.

### 4.3 Statuses and columns

The board columns, in order, are:

| Stored status | Column label | Meaning |
|---|---|---|
| `todo` | TODO | Accepted, ready, not currently being worked on |
| `working` | WORKING | Actively being worked on by an agent |
| `needs_you` | NEEDS YOU | Blocked on a human decision or answer |
| `error` | ERROR | Stopped by a failure and needing intervention |
| `done` | DONE | Verified complete |
| `deferred` | DEFERRED | Deliberately put aside |

A recoverable compiler error, failed attempt, or test warning is recorded as an error event on the task while the task can remain `working`. The task enters `error` only when the agent has stopped because of it. This keeps the error column meaningful.

Questions do not create separate cards. A question is attached to its task. Only a **blocking** question moves its task to `needs_you`. A non-blocking question remains visible on the task without stopping work.

### 4.4 `questions` and `answers`

`questions` holds:

- `id`, `task_id`, the prompt, `blocking` (0/1), `created_at`, and optional `withdrawn_at`.

`answers` holds:

- `id`, a unique `question_id`, the answer body, author, and `created_at`.

There is at most one answer per question. A question's display state is derived:

- **answered** when an answer row exists;
- **withdrawn** when `withdrawn_at` is set and there is no answer;
- **open** otherwise.

Question display keys are `Q-<id>` and are unique within the project. Answers preserve the question text and decision history; they do not overwrite the question.

### 4.5 `events`

Every mutation records an append-only event for its task:

- `id`, `task_id`, `type`, human-readable `message`, `data_json`, `actor`, and `created_at`.

Event types in v1 include `task.created`, `task.status_changed`, `task.note`, `task.error`, `question.asked`, `question.answered`, and `question.withdrawn`. The task's current state lives in `tasks`; `events` supplies the visible history. Both are written in the same transaction.

Events are never edited or deleted by the CLI. There is no delete-task command in v1: history stays attached to its task.

## 5. Workflow rules

The CLI validates explicit moves:

| Current status | Allowed `move` targets |
|---|---|
| `todo` | `working`, `deferred` |
| `working` | `todo`, `error`, `done`, `deferred` |
| `needs_you` | none directly; resolve questions first |
| `error` | `todo`, `working`, `deferred` |
| `done` | `working` (reopen) |
| `deferred` | `todo` |

Additional rules:

- `move ... needs_you` is rejected. Use `kanbug ask <task> <prompt> --blocking`.
- `ask --blocking` is allowed from `todo`, `working`, `error`, or an existing `needs_you`. It records the question and moves the task to `needs_you` if needed. A blocking question cannot be added to a `done` or `deferred` task.
- When the last open blocking question is answered or withdrawn, a task in `needs_you` returns to `todo` in the same transaction. An agent resumes by moving it to `working`. Answering a non-blocking question never changes status.
- `add` may create a task with an initial `todo`, `working`, `error`, `done`, or `deferred` status for setup/import. It rejects initial `needs_you`; a task only enters that state with a blocking question.
- `done` requires a verified result. The agent records that verification in the task body or an event before moving it.
- Every accepted status change updates `updated_at`, sets or clears `completed_at`, and appends a `task.status_changed` event.
- Failed validations roll back the transaction and do not change the database or send a change notification.

## 6. Writer contract: the `kanbug` CLI

The CLI is the sole supported writer. Direct SQL by an agent is not part of the contract.

Global options go before the command:

```text
kanbug [--project <folder|name|uuid>] [--actor <name>] <command> ...
```

If `--project` is omitted, normal commands match the current directory and its ancestors against the `meta.project_path` values in the discovered databases. `init` uses the current directory unless `--project` is supplied. A project folder selector matches its recorded path; a project name or UUID is the reliable selector after the folder has moved. `--actor` defaults to `agent` and labels events and answers.

Commands:

| Command | Result |
|---|---|
| `init [--name NAME] [--prefix PREFIX]` | Create the database in Application Support for this project folder, or validate the existing one |
| `projects [--json]` | List every project with its folder, UUID, folder-exists status, and database path |
| `migrate-directory-names` | One-time rename of legacy bare-UUID database directories to the readable slug-uuid8 layout |
| `set-path NEW_PROJECT_FOLDER [--name NEW_PROJECT_NAME]` | After human confirmation, update the recorded project path and optionally display name; also renames the database directory to slug-uuid8 |
| `delete-project --confirm` | After explicit human approval, permanently remove a dangling project's database directory and sidebar item |
| `add TITLE [--kind KIND] [--status STATUS] [--release v1\|v2] [--priority PRIORITY] [--body TEXT]` | Create a task and a `task.created` event |
| `move TASK STATUS` | Validate and apply a workflow transition |
| `note TASK TEXT [--kind note\|error]` | Append a note or a recoverable error event; status is unchanged |
| `ask TASK PROMPT [--blocking]` | Add a question; if blocking, apply the human-blocking transition |
| `answer QUESTION TEXT` | Record the answer; resolve a waiting task when appropriate |
| `withdraw QUESTION` | Withdraw an unanswered question; resolve a waiting task when appropriate |
| `list [--status STATUS] [--release v1\|v2] [--json]` | Print task summaries; JSON is the machine-readable read model |
| `show TASK [--json]` | Print a task with its questions, answers, and event history |
| `doctor` | Validate schema, integrity, foreign keys, and question/status invariants |
| `help` | Usage |

`TASK` accepts either the numeric ID or the project-qualified key. Questions accept `Q-<id>` or a numeric ID.

Every successful mutation follows the same order:

1. Begin the write transaction.
2. Validate and modify task state.
3. Insert the matching event row(s).
4. Commit.
5. Post one Darwin notification for the project.

Creating a new project database posts the content-free `net.kuyawa.kanbug.projects.changed` notification so the app rescans the Projects folder. `set-path` updates metadata in a transaction and posts the project's change notification and the project-list notification, so the app follows a renamed database directory. A notification is never sent before commit and a notification failure never turns a committed write into a failed write. Exit status is 0 for success, 1 for a domain/I/O failure, and 2 for invalid usage. Mutations are idempotent only where explicitly stated (`init`); repeating `add` creates another task.

## 7. Reading model and presentation

The app builds an in-memory `ProjectSnapshot` from one read transaction per project:

- project metadata;
- all tasks;
- questions with their answer, if any, and derived question state;
- events grouped by task in insertion order.

The board groups tasks by `status`. Within a column, tasks sort by priority (`critical`, `high`, `normal`, `low`), then most recently updated, then descending ID. The sidebar shows the project name and compact counts for working, needs-you, and error tasks.

### 7.1 Window and views

- **Sidebar:** native macOS project list discovered by scanning the Application Support Projects folder. There is no Add Project control, folder chooser, Remove Project action, bookmark, or sidebar registry. Project rows show name, working/needs-you/error counts, and a warning icon when the recorded project folder is missing. The whole footer row is one button; its folder icon opens the shared Projects directory in Finder, and it does not add, remove, or edit a project.
- **Board:** six columns in the fixed order TODO, WORKING, NEEDS YOU, ERROR, DONE, DEFERRED. Columns share the available width when possible and scroll horizontally when the window is too narrow. Each column shows its label, count, and a calm empty state.
- **View picker and list:** the toolbar's first, separate capsule group is the Board/List/Report option switcher (columns, list, and chart icons); the second group is the action cluster. The list uses the same snapshot as the board and shows every task. Its default order is Working first, then newest created. **State** filters include All states plus all six statuses; **Type** filters include All types plus Bug, Feature, Chore. Both filters compose with one of seven `TaskListSort` choices: Working first (default), State, Newest created, Recently updated, Type, Priority, or Unsorted (task ID order). The State, Type, and Sort controls are native menu-style Pickers; their value portions have fixed widths fitted to the widest option, so changing the selection does not resize them. Reset restores all states, all types, and Working first. An empty filtered result is distinct from a project with no tasks. Clicking a row opens the same read-only detail sheet as a board card. View, filter, and sort choices are UI state only; they never modify the database.
- **Activity report:** the third view option is global across every loaded project, regardless of which sidebar row is selected. Its segmented option-button picker chooses Day, Week, or Month: rolling local-calendar windows of today, the last 7 days, or the last 30 days (start inclusive, tomorrow midnight exclusive). `ActivityReportBuilder` derives everything from the same per-project read snapshots. It reports created issues, fixed issues (from `completed_at`), bug fixes, and overall completion. A **Status totals** section below the metric cards shows current counts for all six statuses (Todo, Working, Needs you, Error, Done, Deferred) as a proportional bar plus count cards; no individual task rows are shown. **Projects by work done** is ordered by fixed-in-range, then lifetime done, then total, and each project shows counts for created/fixed/bugs/questions plus a completion progress bar. Period, view mode, and list/filter/sort state live in `AppModel` UI state and are never written to task databases.
- **Cards:** rounded native surfaces with a status accent, task key, kind, title, priority/release chips where present, and indicators for open questions or errors. Titles wrap; there are no edit affordances.
- **Detail:** clicking a card opens a read-only detail sheet. It shows the full title, state, metadata, body, the Q&A thread, and the chronological event history. This is where Kanbug functions as the history record.
- **Help:** **Help → Using Kanbug with AI Agents** and the toolbar Help button open the same standalone, scrollable documentation window. It explains the bundled CLI path, Application Support database location, project discovery, new-project setup, starter prompt, lifecycle commands, and safety rules. The same guide appears in README.md.
- **Toolbar and appearance:** the toolbar has two explicit capsule-backed groups: the Board/List/Report switcher first, then the action cluster ordered Refresh, text size, theme, Help. macOS 26's automatic glass grouping is suppressed for these items because it split the controls into inconsistent pills; each group shares its own capsule background. Refresh is the most-used control and carries the ⌘R shortcut. The text-size button cycles Small, Medium, and Large (the default is Medium). The theme button cycles System → Light → Dark with a half-circle, sun, or moon icon; it is a cycling button, not a dropdown. Theme and size persist in app preferences and apply to both the main window and Help. Help opens the same window as the menu item.
- **Project states:** each project has its own loading, ready, read-error, and missing-path-warning state. On a read error the last good board remains visible with a small error banner rather than disappearing. A missing project-folder reference is a non-fatal banner above the board: it names the missing path and shows the agent command to run. The app does not change the reference. A database that disappears is dropped by the next Projects scan.
- **Design:** native macOS materials and system colors, selectable Light/Dark/System appearance, clear status accents (blue for working, purple for needs-you, amber/red for error, green for done). The app icon, sidebar mark, and welcome mark use the same white `ladybug.fill` glyph on a flat brand-red rounded square; the app icon is regenerated by `scripts/make-icon.py`. Motion is restrained. No drag and drop, inline renaming, text entry, checkboxes, or task-context editing controls exist.
- **Window lifecycle:** the main window's size is saved whenever it is resized and restored (clamped to the current screen's visible area and the minimum window size) on the next launch. The Help window's size is not stored as the main window's preference. Kanbug terminates when the last window closes; closing the main window while Help remains open keeps the app alive until Help closes.

The **single manual refresh icon** is a toolbar button with tooltip and ⌘R shortcut, alongside the appearance, text-size, and Help controls. It rescans the Projects folder and reloads the selected project from disk. There is no polling control, watcher toggle, or pause button to manage.

## 8. Live refresh: Darwin notifications

SQLite is the database; notifications are not a second event log. A notification is a content-free invalidation hint: "this project may have changed, read it again."

The fix string is `net.kuyawa.kanbug.project.<project_uuid>.changed`. Both the CLI and app get it from one function in `KanbugCore`. The image embeds only the stable project UUID, never status, counts, or paths.

After a successful task commit or `set-path`, the CLI calls `notify_post`. The app registers through `notify_register_dispatch` for every loaded project and cancels the registration when a project is removed or its UUID changes. The app registers before treating a project as fully initialized; it performs another read after registration to close the gap between the UUID lookup and registration.

`init` posts a separate content-free project-list fix `net.kuyawa.kanbug.projects.changed`. The app registers for that name once and rescans the Projects folder on receipt; new databases are loaded without waiting for a relaunch. The same rescan happens on launch, activation, wake, selection, and manual refresh, so a missed list notification only delays the sidebar update.

On callback:

1. Mark that project dirty.
2. Coalesce a burst for roughly 40 ms.
3. If a read is already in flight, leave the dirty marker set; read again after it finishes.
4. Read a fresh consistent snapshot on a background queue.
5. Publish the snapshot on the main actor.

Darwin notifications may be coalesced and are not queued while the app is not listening. That is safe because no state is carried in them. The app reloads on launch, when it becomes active, after system wake, when a project is selected, and through the manual refresh button. An idle app has no polling timer and no database reads caused by timers.

A notification failure never fails the write. A lost notification cannot corrupt or lose data; it can only delay a visual refresh until the next reload point. Notifications are treated as untrusted hints: the app never trusts a notification to provide data.

SQLite/WAL file watching, `NSDistributedNotificationCenter`, user-facing `UserNotifications`, and connection-local SQLite update hooks are not used. WAL file events do not correspond cleanly to committed snapshots, distributed notifications are documented as expensive with unbounded latency, and update hooks do not cross processes.

### 8.1 App Sandbox, data location, and distribution

The v0.1.0 release is distributed by direct download: a Developer ID Application signature, hardened runtime, secure timestamp, notarization, and a stapled ticket. Mac App Store distribution is out of scope. The release archive is `dist/Kanbug-0.1.0-notarized.zip`. `scripts/notarize-app.sh` remains gated by `KANBUG_RELEASE_READY=1` and must only run after QA is complete and a release is explicitly approved; development builds made without a signing identity are ad-hoc and sandboxed.

App Sandbox is enabled on the app. Its entitlements are:

- `com.apple.security.app-sandbox`

It has no network, user-selected-file, bookmark, Apple Events, Downloads, or Desktop entitlement. The CLI is an unsandboxed developer tool invoked by the user or harness; the app never launches it. A copy is embedded in the app at `Contents/Helpers/kanbug` so the app's notarization ticket covers the distributed writer as well.

**All task databases live in the app's sandbox container**, under `~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects/<project-slug>-<uuid8>/kanbug.sqlite`. This is inside the container's Application Support directory, not in `/Applications/Kanbug.app` and not in the project folder. The container directory is automatically accessible to the sandboxed app; the unsandboxed CLI computes the same path from the fixed `net.kuyawa.kanbug` bundle identifier. The app bundle contains code, resources, and the CLI helper only.

There is no `NSOpenPanel`, folder picker, bookmark, or sidebar registry. The app scans its Projects folder to find databases. For the missing-folder warning it checks only filesystem metadata (existence and directory type) on the recorded absolute project path; it does not read the folder's contents. The app opens databases read-only and contains no write statements. Because the database files are in its writable container, read-only behavior is an application-level guarantee rather than an OS-level one. The CLI is the only writer.

Darwin notification delivery was verified with App Sandbox enabled. If a future OS or signing configuration blocks `notifyd`, the app already shows the manual fallback state and exposes the refresh icon. A post-commit doorbell-file fallback is designed but not implemented.

## 9. Dogfooding

This repository is the first project:

- `AGENTS.md` is the authoritative operating guide for agents using the CLI. Historical Markdown-era notes are kept separately and are not instructions.
- The temporary `todo.md` listed high-level delivery phases only; it was removed after the migration to the database.
- The Kanbug project's database is in the container's `Kanbug/Projects/kanbug-36af30a4/kanbug.sqlite` folder. It began in the earlier project-local `.kanbug` layout and was moved to Application Support when central storage was adopted; the old `.kanbug` folder was removed. Its database directory was later renamed from the bare UUID to the readable slug-uuid8 layout.
- Phases are entered as tasks. Finished phases are marked done; anything genuinely unfinished is entered as `todo`, `needs_you`, `error`, or `deferred` as appropriate.
- Questions and answers already settled in the harness can be recorded as an answered thread; unresolved decisions stay open.
- Build errors can be recorded with `note --kind error` while a recoverable phase continues. An `error` task is only for a real stop.
- The database's event history is the authoritative record; the temporary Markdown plan is removed after the migration is verified, so the two cannot drift.

## 10. Verification and build artifacts

The Swift package provides:

- a `KanbugCore` library target;
- a `kanbug` executable target;
- a `KanbugApp` executable target assembled into a `.app` bundle;
- core tests covering schema creation, task transitions, question/answer flow, history events, read snapshots, and persistent WAL sidecars.

`scripts/build-app.sh` creates `dist/Kanbug.app` with a bundled CLI helper, plus a runnable signed CLI at `dist/bin/kanbug`. `CODESIGN_IDENTITY` selects the Developer ID Application signing identity; without it the script builds an ad-hoc, sandboxed local development app. `scripts/notarize-app.sh` submits the signed app with `notarytool`, staples the ticket, validates it, and runs a Gatekeeper assessment. Notarization credentials are not stored in the repository. A release verification covers:

1. `kanbug init`, projects, set-path, add/move/note/ask/answer/withdraw/list/show/doctor.
2. The per-project database identity, Application Support path, discovery, and schema.
3. A live CLI change reaching a running app through the notification path.
4. Manual refresh and launch recovery.
5. The app's read-only database access.
6. The dogfood database's final task/history state.
7. Auto-discovery, the missing-folder warning, relaunch, and live notifications still reaching the app.

## 11. Explicit non-goals for v1

- Editing, drag-and-drop, answering questions, or creating tasks inside the app.
- Markdown task files or a committed index file.
- One shared database (or shared task table) across projects; the databases share only an Application Support directory.
- Cloud sync, multiple users, a server, or network access.
- MCP tooling; a typed MCP server may wrap the same CLI/core later.
- Search/filtering, archive/export UI, notifications shown to the user, task deletion, or bulk editing.
- Mac App Store distribution.

These are candidates for v2 or later, and are represented in the dogfood database as deferred/todo work where appropriate.
