# Kanbug

Kanbug is a local, read-only macOS app for viewing the work AI agents maintain through the bundled `kanbug` CLI. It shows all of your projects in one place: a Kanban board, a filterable list, and an all-project activity report.

Requires macOS 14 or later.

## Install

1. Unzip `Kanbug-0.1.0-notarized.zip`.
2. Move `Kanbug.app` to Applications and open it.

The app is Developer ID signed, notarized, and App Sandboxed. It reads task databases only; it never edits tasks or answers questions.

![Kanbug board](docs/screenshots/kanbug-board.png)

## Views

- **Board** — six status columns from Todo through Deferred.
- **List** — every issue in one list, with State/Type filters and seven sort options. Its default is Working first.
- **Report** — activity across all projects with a Day/Week/Month picker, created/fixed totals, bug fixes, overall progress, status totals, and per-project completion bars.

![Kanbug list view](docs/screenshots/kanbug-list.png)

![Kanbug activity report](docs/screenshots/kanbug-report.png)

The toolbar has a Board/List/Report group, followed by Refresh, Text size, Theme, and Help. The footer folder button opens the database folder in Finder.

If a project folder is missing, the app shows a centered **Project folder not found** message and disables the toolbar for that selection. Use the sidebar to pick another project.

## Using Kanbug with AI agents

**CLI ON THIS MAC:** `/Applications/Kanbug.app/Contents/Helpers/kanbug`

**DATABASES LIVE IN:** `~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects`

Kanbug is the read-only view. Your agent writes through the bundled command-line tool, and the sidebar shows every database in Kanbug's Application Support folder.

### The short version

A Kanbug project is a project folder whose path is recorded in a Kanbug database. All databases live together inside Kanbug's Application Support folder, shown above. The agent opens them through the CLI. The app opens the same files read-only and turns them into a board, a task list, or an all-project activity report.

The database folder is inside Kanbug's sandbox container, not inside the /Applications/Kanbug.app bundle. App updates replace the bundle without touching the databases.

The app and the CLI do not talk to each other through a server, port, or socket. They share a database file; the CLI also sends a lightweight macOS notification so the app knows when to reread it.

The agent does not need the app to be open, and it does not need the sidebar. The app can stay closed while the agent works. Every database in the Projects folder appears in the sidebar automatically.

### Set up a new project

1. Tell the agent where the CLI is and which project folder it manages. The starter prompt below has the right shape.
2. If no database references that folder and no database is dangling, the agent runs init once. Kanbug creates the database in its Application Support folder and records the project folder path. A short prefix such as NEW becomes the task-key prefix: NEW-1, NEW-2, and so on.
3. There is no Add Project step and no folder picker. Every database in Kanbug's Projects folder appears in the sidebar automatically, including databases created while the app is running.
4. If a project folder is moved, renamed, or deleted outside Kanbug, the next refresh shows a warning on that project. Kanbug leaves the database and its recorded reference untouched. If this folder has no database, the agent checks the database records for a dangling reference and asks you whether it is the moved or renamed folder before reconnecting it.
5. Later CLI writes refresh the view automatically; the toolbar refresh icon rechecks the database folder and reloads it if needed.

### Starter prompt

Replace the placeholders before sending: `<PROJECT_FOLDER>` is the absolute project path, `<PROJECT_NAME>` is its display name, and `<PROJECT_PREFIX>` is 1–6 uppercase letters or digits. The actual CLI path for this Mac is already filled in. The database itself is not placed in the project folder.

```text
Use Kanbug as the task tracker for "<PROJECT_FOLDER>".

CLI: /Applications/Kanbug.app/Contents/Helpers/kanbug
Database folder: ~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects
Kanbug keeps the database in its Application Support folder. This folder is the project reference.

Global options (--project, --actor) go before the command. Always pass the project explicitly:
"/Applications/Kanbug.app/Contents/Helpers/kanbug" --project "<PROJECT_FOLDER>" <command>

If no Kanbug database matches this project folder and none is dangling, initialize it once:
"/Applications/Kanbug.app/Contents/Helpers/kanbug" --project "<PROJECT_FOLDER>" init --name "<PROJECT_NAME>" --prefix "<PROJECT_PREFIX>"

Before initializing, check "/Applications/Kanbug.app/Contents/Helpers/kanbug" projects --json. If no record matches this folder but a record has projectPathExists=false, do not init and do not search the disk or Trash. Check only the recorded parent folder for a likely renamed sibling, then ask me whether I moved or renamed that folder there, moved it out of scope, or deleted it. If I give a new location, ask me for the new project name, then run:
"/Applications/Kanbug.app/Contents/Helpers/kanbug" --project <PROJECT_UUID> set-path "<PROJECT_FOLDER>" --name "<NEW_PROJECT_NAME>"
That updates the path, display name, and database directory. Do not change the UUID, task keys, or task data. If I confirm the folder was deleted and ask to remove its database and sidebar item, run:
"/Applications/Kanbug.app/Contents/Helpers/kanbug" --project <PROJECT_UUID> delete-project --confirm
Only when no database matches and none is dangling, run init.

Then inspect existing work with list and show, and break my request into tasks with add. Move an item to working when you start it. Record verification with note before moving it to done. Record recoverable failures with note --kind error and keep working; use move error only when you are actually stopped. Use ask ... --blocking only when you cannot continue, then wait for my answer. Record my real reply with --actor human answer <question-id> "..." and never answer your own questions. Use add ... --release v2 --status deferred for out-of-scope ideas.

Never edit the database directly and never try to edit tasks in the app. Run "/Applications/Kanbug.app/Contents/Helpers/kanbug" help or "/Applications/Kanbug.app/Contents/Helpers/kanbug" --project "<PROJECT_FOLDER>" doctor when unsure.
```

### How each side finds the project

- **CLI:** `--project` accepts a project folder path, a project name, or a project UUID. Without it, the CLI checks the current folder and its ancestors against the paths recorded in Kanbug's databases. It does not scan your home folder and it does not read the app's sidebar. Passing `--project` explicitly is the safest choice.
- **App:** it scans the Projects folder in its Application Support container every time it loads or refreshes, so every database appears automatically. No folder chooser, bookmark, or user-selected file entitlement is involved.
- **Missing reference:** if the stored project folder no longer exists, selecting that project shows a centered Project folder not found screen and disables the toolbar. The app does not modify anything. The agent checks `projects --json` for a dangling database and inspects only the recorded parent folder, never the rest of the disk or Trash. It asks whether the folder was moved or renamed, moved out of scope, or deleted. After your approval, `set-path --name` relinks it; `delete-project --confirm` removes a deleted folder's database and sidebar item.
- **Updates:** after each successful CLI change, the CLI posts a notification and the app rereads the same SQLite file. There is no server, port, or socket. The app has no write path to task data.
- **There is no separately installed kanbug command on PATH right now.** Use the helper inside Kanbug.app (shown above), or add your own shortcut to it.

### What the agent will run

Put the CLI path and `--project` before the command. The short commands below show only the command portion. Run the CLI's help command for the full reference.

| Command | Description |
|---|---|
| `help` | Full command reference. |
| `projects --json` | List every project with its folder, UUID, folder-exists status, and database path. |
| `migrate-directory-names` | One-time rename of old UUID database folders to readable name-UUID folders. |
| `doctor` | Check database integrity and workflow rules. |
| `list` | List task summaries. |
| `show KAN-8` | Show one task, its questions, and its history. |
| `add "Fix the login crash" --kind bug --release v1` | Create a task. |
| `move KAN-8 working` | Start or resume a task. |
| `note KAN-8 "Verified: tests pass"` | Add evidence before moving to done. |
| `note KAN-8 "Build failed" --kind error` | Record a recoverable failure; status is unchanged. |
| `ask KAN-8 "Should we keep the old format?" --blocking` | Ask a human and pause the task. |
| `answer Q-8 "Keep it for one release"` | Record a real human reply; add `--actor human` before the command. |
| `set-path "/new/project/folder" --name "New Name"` | After approval, relink a moved or renamed folder; updates its name and database folder. |
| `--project <uuid> delete-project --confirm` | After approval, remove a dangling project's database and sidebar item. |
| `move KAN-8 done` | Mark a verified task complete. |
| `add "Full-text search" --release v2 --status deferred` | Postpone a feature to v2. |

### Rules the agent should follow

- Never edit the SQLite file directly. The CLI validates the change, records it in the task's history, and sends the update in one step.
- The app is a viewer. Tasks, statuses, and answers are never edited in the app; questions and their answers happen in the harness.
- Only record `--actor human` when the human actually answered. An agent must not answer its own blocking question.
- Record verification evidence with note before moving a task to done. A recoverable error stays in working; move a task to error only when work is actually stopped.
- Release is planning metadata, not a status. Postpone out-of-scope features with `--release v2` and status deferred.
- If a project folder is missing, never run init for it or search the disk or Trash. Check `projects --json`, look only in the recorded parent folder for a likely renamed sibling, ask what happened and whether to delete the database and sidebar item; act only after the user's answer. The app never repairs the reference itself.

For the complete command list, run the CLI's help command. The Kanbug repository also contains [AGENTS.md](AGENTS.md) for agents and [architecture.md](architecture.md) for the design.

Made with ♥️ by DeepSeek
