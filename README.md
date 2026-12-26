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

## Use with an AI agent

Give your agent the bundled CLI path and the project folder:

```text
/Applications/Kanbug.app/Contents/Helpers/kanbug
```

The agent uses the CLI, never the app UI. The app can stay closed while the agent works. For the full protocol, including how to ask before relinking or deleting a missing project, read [AGENTS.md](AGENTS.md).

Start a project:

```bash
/Applications/Kanbug.app/Contents/Helpers/kanbug --project "/path/to/project" init --name "My App" --prefix MYA
/Applications/Kanbug.app/Contents/Helpers/kanbug --project "/path/to/project" add "Crash on launch" --kind bug --priority high
```

`kanbug help` lists every command. Project databases live in:

```text
~/Library/Containers/net.kuyawa.kanbug/Data/Library/Application Support/Kanbug/Projects/<project-slug>-<uuid8>/kanbug.sqlite
```

## Development

```bash
swift test
./scripts/build-app.sh
```

`build-app.sh` creates the sandboxed app and bundled CLI. With `CODESIGN_IDENTITY` set, it also applies a Developer ID signature and hardened runtime. Notarization is the final release step in `scripts/notarize-app.sh`.

See [architecture.md](architecture.md) for the internals.

Made with ♥️ by DeepSeek
