# Kanbug agent guide

This is the operating guide for AI agents working in a Kanbug-managed project. It is the
authoritative agent protocol. `architecture.md` explains the internals.

## Non-negotiable rules

1. **Never edit task data directly.** Do not open the SQLite files in Kanbug's Application
   Support folder with `sqlite3`, a database browser, a script, or raw SQL. The `kanbug` CLI
   is the only writer. It keeps state changes, validation, and event history in one transaction.
2. **The Mac app is read-only.** Never look for a way to edit tasks, move cards, or answer
   questions in the app. It is only a presentation and history view.
3. **Only a real human response is a human answer.** Do not invent answers or mark your
   own question answered. Record a reply with `--actor human` only when the harness has
   actually received one.
4. **Never claim `done` without verification.** Record the verification evidence in the
   task history first.

## Find the writer and the project

From this repository, the built writer is `./dist/bin/kanbug`. The released app also
contains the writer at `Kanbug.app/Contents/Helpers/kanbug`.

> **Downloaded app:** after moving `Kanbug.app` to Applications, use
> `/Applications/Kanbug.app/Contents/Helpers/kanbug` instead of the repository's `dist`
> path. Its databases live in
> `~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects/`.

The writer can be installed as `kanbug` on a developer's PATH. Run `kanbug help` for the
command list.

```bash
./dist/bin/kanbug --project /path/to/project list
./dist/bin/kanbug --project /path/to/project doctor
```

Global options (`--project`, `--actor`) go **before** the command. `--project` accepts a
project folder path, a project name, or a project UUID. Normal commands can omit it when
the current directory is inside a registered project folder; the CLI matches the current
directory and its ancestors against the project paths recorded in the databases. `init`
acts on the current directory unless `--project` is given.

All databases live together in Kanbug's sandbox container:

```text
~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects/<project-slug>-<uuid8>/kanbug.sqlite
```

The directory name is the project display name reduced to lowercase alphanumerics,
a hyphen, and the first eight characters of its UUID; for example
`lumennotes-e0d43dfb` for “Lumen Notes”. `kanbug projects [--json]` lists every database
with its project UUID, recorded folder, database path, and whether that folder exists.
The project folder is only a reference; the database is not stored in it.

### If this folder does not match a project

Run `kanbug projects --json` from the current folder. If a record's `projectPath` matches
this folder, use that project. Otherwise, inspect records whose `projectPathExists` is
false: these are **dangling databases** whose recorded source folder is missing, was
renamed or moved, or was deleted. The app only shows a warning; it never repairs the reference.

Check only the recorded path and, if its parent directory exists, the **immediate
children of that parent directory**. Do not search the rest of the disk, use Spotlight or
`mdfind`, or look in the Trash. Never try to recover a deleted folder or relink to a
Trash path. A similar sibling name is only a lead, never proof.

- **No dangling databases:** treat this as a new project. Run
  `kanbug --project "$PWD" init` (with appropriate `--name` and `--prefix`) and continue;
  no confirmation is needed.
- **One or more dangling databases:** do not run `init` and do not infer which database
  belongs here. Ask the user first. If there is a likely renamed sibling in the recorded
  parent directory, ask:

  > I couldn't find the project folder `<old_path>` for `<project_name>` (`<uuid>`), but
  > I found `<candidate>` in the same parent folder. Did you rename or move it there?

  Otherwise ask, listing all dangling records if there are several:

  > I couldn't find the project folder `<old_path>` for `<project_name>` (`<uuid>`). I
  > checked its parent folder but couldn't identify it. Did you move it out of scope?
  > Where exactly? Or did you delete it? If you deleted it, should I delete its Kanbug
  > database and remove the project from the sidebar? Let me know what you'd like me to
  > do.

- If the user supplies a new folder location, verify that it exists, then ask what the
  new project name should be (suggest that folder's name). Only after that answer, run:

  ```bash
  kanbug --project <UUID> set-path "$PWD" --name "<new project name>"
  ```

  This updates `project_name` and `project_path` and renames the database directory to
  `<new-name-slug>-<same uuid8>`. The UUID, key prefix, task keys, and all task data stay
  unchanged.
- If the user says the folder was deleted and explicitly agrees to remove its database,
  run:

  ```bash
  kanbug --project <UUID> delete-project --confirm
  ```

  This permanently removes the database directory and its sidebar item. Never delete a
  database without that explicit agreement; if the user wants it left dangling, do nothing.
- If the user says no candidate belongs to this folder, it is a new project. Initialize
  its database and leave every dangling database untouched.

Never decide that a dangling database belongs to this folder from a similar name, path,
or directory adjacency without the user's answer. Never add a marker file to a project
folder. `set-path` requires the new folder to exist and rejects a folder already
registered to another project. After the update, `--project` with the new folder works
again.

Task keys in this repository use the `KAN-` prefix. In another project use its own
prefix. IDs are stable; never renumber or reuse a task ID.

## First look

Before changing anything, run `doctor` and inspect the existing record:

```bash
./dist/bin/kanbug --project "$PWD" doctor
./dist/bin/kanbug --project "$PWD" list
./dist/bin/kanbug --project "$PWD" show KAN-8
```

If `doctor` reports a problem, stop and report it. Do not repair the database by hand.
Search the list before adding a task so you do not duplicate existing work.

## Lifecycle

The status is the column; never set it in two places.

| Status | Use it when |
|---|---|
| `todo` | Accepted, ready, not started |
| `working` | You are actively working on it |
| `needs_you` | Blocked on a human answer |
| `error` | Stopped by a failure and needing intervention |
| `done` | Verified complete |
| `deferred` | Deliberately parked |

Before starting:

```bash
kanbug move KAN-12 working
```

Before calling something done, add the verification result as a note, then move it:

```bash
kanbug note KAN-12 "Verified: swift test passes; launched app and checked the board."
kanbug move KAN-12 done
```

A `done` task may be reopened with `move KAN-12 working`. Prefer moving the existing task
over creating a duplicate.

### Errors

A failure you can recover from does **not** move the task out of `working`. Record it and
continue:

```bash
kanbug note KAN-12 "Build failed: missing module Foo. Investigating." --kind error
```

Use `move KAN-12 error` only when you have actually stopped because of the failure.
Resume with `move KAN-12 working` after resolving it. The full error remains in history.

### Questions and human input

Questions and answers happen in the harness. Use the CLI to record them:

```bash
# Truly blocking: the task moves to NEEDS YOU.
kanbug ask KAN-12 "Should we keep backward compatibility with format v1?" --blocking

# A non-blocking decision for later: status is unchanged.
kanbug ask KAN-12 "Should search cover all projects in v2?"
```

The last line prints a question key such as `Q-7`. Do not edit a waiting task or move it
directly; while a blocking question is open the CLI rejects that. When the human answers
in the harness, record the real reply with the human actor:

```bash
kanbug --project /path/to/project --actor human answer Q-7 "Keep compatibility for one release."
```

Put global options such as `--project` and `--actor` before the command, not after it.
Answering or withdrawing the last open blocking question returns the task to `todo`.
Inspect it and `move` it to `working` to resume. Use `kanbug withdraw Q-7` for a question
that is no longer relevant.

Do not use a blocking question for a preference you can reasonably choose yourself.
Blocking means work cannot continue without the answer.

### Version planning and deferred work

`release` is planning metadata, not a status:

```bash
kanbug add "Full-text search" --kind feature --release v2 --status deferred
```

A planned v2 item can also be left in `todo` with `--release v2`. `deferred` means it was
deliberately parked. Do not mark a feature as postponed without recording whether it is
actually deferred.

## Command reference

```text
init [--name NAME] [--prefix PREFIX]
projects [--json]
migrate-directory-names
set-path NEW_PROJECT_FOLDER [--name NEW_PROJECT_NAME]
delete-project --confirm
add TITLE [--kind bug|feature|chore] [--status todo|working|error|done|deferred]
          [--release v1|v2] [--priority critical|high|normal|low] [--body TEXT]
move TASK STATUS
note TASK TEXT [--kind note|error]
ask TASK PROMPT [--blocking]
answer QUESTION TEXT
withdraw QUESTION
list [--status STATUS] [--release v1|v2] [--json]
show TASK [--json]
doctor [--json]
```

Notes:

- `TASK` accepts `KAN-12` or `12`; questions accept `Q-7` or `7`.
- `add` cannot create a task directly in `needs_you`. Use `ask --blocking` for that.
- `move ... needs_you` is intentionally rejected. Only a blocking question enters that
  column.
- `--json` is available on `projects`, `list`, `show`, and `doctor` for machine-readable output.
- Every successful task change updates the task, appends its history, and notifies the app.
  `init` and `set-path` update project metadata and notify the app as well. Do not restart
  the app, write a sidecar, or update an index yourself.
- `set-path --name` is the approved relink operation for a renamed or moved project
  folder; it updates the recorded path and display name and renames the database directory.
- `delete-project --confirm` permanently removes a dangling project's database directory
  after the user explicitly agrees to delete the database and its sidebar item.
- A rejected command changes nothing. Check `show` before retrying so you do not create
  duplicate tasks/notes.

## Working on Kanbug's own source

The Kanbug repository dogfoods this protocol in its database in the Kanbug Application
Support container (project `Kanbug`, key prefix `KAN`). Locate it with `kanbug projects`
or use `--project "$PWD"`. For source changes:

```bash
swift test
./scripts/build-app.sh
```

The app bundle is `dist/Kanbug.app`; the writer is `dist/bin/kanbug`. The release/signing
steps are documented in `architecture.md` and `README.md`.

**Release status:** v0.1.0 has been Developer ID signed, notarized, stapled, and archived
as `dist/Kanbug-0.1.0-notarized.zip`. `scripts/notarize-app.sh` stays gated by
`KANBUG_RELEASE_READY=1`; future rebuilds and releases still require explicit user approval.
