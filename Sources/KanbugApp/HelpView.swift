import SwiftUI
import AppKit

struct HelpView: View {
    @State private var copied = false
    private let cliPath = HelpContent.cliPath
    private var prompt: String { HelpContent.starterPrompt(cliPath: cliPath) }

    private let commands: [(String, String)] = [
        ("help", "Full command reference."),
        ("projects --json", "List every project with its folder, UUID, folder-exists status, and database path."),
        ("migrate-directory-names", "One-time rename of old UUID database folders to readable name-UUID folders."),
        ("doctor", "Check database integrity and workflow rules."),
        ("list", "List task summaries."),
        ("show KAN-8", "Show one task, its questions, and its history."),
        ("add \"Fix the login crash\" --kind bug --release v1", "Create a task."),
        ("move KAN-8 working", "Start or resume a task."),
        ("note KAN-8 \"Verified: tests pass\"", "Add evidence before moving to done."),
        ("note KAN-8 \"Build failed\" --kind error", "Record a recoverable failure; status is unchanged."),
        ("ask KAN-8 \"Should we keep the old format?\" --blocking", "Ask a human and pause the task."),
        ("answer Q-8 \"Keep it for one release\"", "Record a real human reply; add --actor human before the command."),
        ("set-path \"/new/project/folder\" --name \"New Name\"", "After approval, relink a moved or renamed folder; updates its name and database folder."),
        ("--project <uuid> delete-project --confirm", "After approval, remove a dangling project's database and sidebar item."),
        ("move KAN-8 done", "Mark a verified task complete."),
        ("add \"Full-text search\" --release v2 --status deferred", "Postpone a feature to v2.")
    ]

    var body: some View {
        ZStack(alignment: .top) {
            BoardBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero
                    factCards
                    shortVersion
                    newProject
                    starterPrompt
                    discovery
                    commandReference
                    agentRules
                    footer
                }
                .padding(.horizontal, 36)
                .padding(.top, 30)
                .padding(.bottom, 34)
                .frame(maxWidth: 840, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 680, idealWidth: 820, minHeight: 600, idealHeight: 840)
    }

    // MARK: - Header

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "book.closed.fill")
                    .kanbugFont(size: 10, weight: .semibold)
                Text("KANBUG HELP")
                    .kanbugFont(size: 10, weight: .bold)
                    .tracking(1.3)
            }
            .foregroundStyle(Color(nsColor: .systemBlue))

            Text("Using Kanbug with AI agents")
                .kanbugFont(size: 32, weight: .bold, design: .rounded)

            Text("Kanbug is the read-only view. Your agent writes through the bundled command-line tool, and the sidebar shows every database in Kanbug's Application Support folder.")
                .kanbugFont(size: 14.5)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var factCards: some View {
        HStack(alignment: .top, spacing: 12) {
            HelpFactCard(
                label: "CLI ON THIS MAC",
                value: cliPath,
                symbol: "terminal.fill",
                color: Color(nsColor: .systemBlue)
            )
            HelpFactCard(
                label: "DATABASES LIVE IN",
                value: HelpContent.abbreviatedProjectsPath,
                symbol: "externaldrive.fill",
                color: Color(nsColor: .systemPurple)
            )
        }
    }

    // MARK: - Sections

    private var shortVersion: some View {
        VStack(alignment: .leading, spacing: 12) {
            HelpSectionHeader(title: "The short version", symbol: "sparkles")
            HelpParagraph("A Kanbug project is a project folder whose path is recorded in a Kanbug database. All databases live together inside Kanbug's Application Support folder, shown above. The agent opens them through the CLI. The app opens the same files read-only and turns them into a board, a task list, or an all-project activity report.")
            HelpParagraph("The database folder is inside Kanbug's sandbox container, not inside the /Applications/Kanbug.app bundle. App updates replace the bundle without touching the databases.")
            HelpParagraph("The app and the CLI do not talk to each other through a server, port, or socket. They share a database file; the CLI also sends a lightweight macOS notification so the app knows when to reread it.")
            HelpParagraph("The agent does not need the app to be open, and it does not need the sidebar. The app can stay closed while the agent works. Every database in the Projects folder appears in the sidebar automatically.")
        }
    }

    private var newProject: some View {
        VStack(alignment: .leading, spacing: 12) {
            HelpSectionHeader(title: "Set up a new project", symbol: "plus.circle.fill")
            HelpStepRow(number: 1, text: "Tell the agent where the CLI is and which project folder it manages. The starter prompt below has the right shape.")
            HelpStepRow(number: 2, text: "If no database references that folder and no database is dangling, the agent runs init once. Kanbug creates the database in its Application Support folder and records the project folder path. A short prefix such as NEW becomes the task-key prefix: NEW-1, NEW-2, and so on.")
            HelpStepRow(number: 3, text: "There is no Add Project step and no folder picker. Every database in Kanbug's Projects folder appears in the sidebar automatically, including databases created while the app is running.")
            HelpStepRow(number: 4, text: "If a project folder is moved, renamed, or deleted outside Kanbug, the next refresh shows a warning on that project. Kanbug leaves the database and its recorded reference untouched. If this folder has no database, the agent checks the database records for a dangling reference and asks you whether it is the moved or renamed folder before reconnecting it.")
            HelpStepRow(number: 5, text: "Later CLI writes refresh the view automatically; the toolbar refresh icon rechecks the database folder and reloads it if needed.")
        }
    }

    private var starterPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                HelpSectionHeader(title: "Starter prompt", symbol: "text.bubble.fill")
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .kanbugFont(size: 11.5, weight: .medium)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copy the starter prompt to the clipboard")
            }

            HelpParagraph("Replace the placeholders before sending: <PROJECT_FOLDER> is the absolute project path, <PROJECT_NAME> is its display name, and <PROJECT_PREFIX> is 1–6 uppercase letters or digits. The actual CLI path for this Mac is already filled in. The database itself is not placed in the project folder.")

            Text(prompt)
                .kanbugFont(size: 11.2, design: .monospaced)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.86))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
        }
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 10) {
            HelpSectionHeader(title: "How each side finds the project", symbol: "magnifyingglass")

            HelpBullet(
                symbol: "terminal.fill",
                color: Color(nsColor: .systemBlue),
                text: "CLI: --project accepts a project folder path, a project name, or a project UUID. Without it, the CLI checks the current folder and its ancestors against the paths recorded in Kanbug's databases. It does not scan your home folder and it does not read the app's sidebar. Passing --project explicitly is the safest choice."
            )
            HelpBullet(
                symbol: "externaldrive.fill",
                color: Color(nsColor: .systemPurple),
                text: "App: it scans the Projects folder in its Application Support container every time it loads or refreshes, so every database appears automatically. No folder chooser, bookmark, or user-selected file entitlement is involved."
            )
            HelpBullet(
                symbol: "exclamationmark.triangle.fill",
                color: Color(nsColor: .systemOrange),
                text: "Missing reference: if the stored project folder no longer exists, selecting that project shows a centered Project folder not found screen and disables the toolbar. The app does not modify anything. The agent checks projects --json for a dangling database and inspects only the recorded parent folder, never the rest of the disk or Trash. It asks whether the folder was moved or renamed, moved out of scope, or deleted. After your approval, set-path --name relinks it; delete-project --confirm removes a deleted folder's database and sidebar item."
            )
            HelpBullet(
                symbol: "bell.badge.fill",
                color: Color(nsColor: .systemGreen),
                text: "Updates: after each successful CLI change, the CLI posts a notification and the app rereads the same SQLite file. There is no server, port, or socket. The app has no write path to task data."
            )
            HelpBullet(
                symbol: "questionmark.circle.fill",
                color: Color(nsColor: .secondaryLabelColor),
                text: "There is no separately installed kanbug command on PATH right now. Use the helper inside Kanbug.app (shown above), or add your own shortcut to it."
            )
        }
    }

    private var commandReference: some View {
        VStack(alignment: .leading, spacing: 10) {
            HelpSectionHeader(title: "What the agent will run", symbol: "chevron.left.forwardslash.chevron.right")
            HelpParagraph("Put the CLI path and --project before the command. The short commands below show only the command portion. Run the CLI's help command for the full reference.")

            VStack(spacing: 0) {
                ForEach(commands.indices, id: \.self) { index in
                    HelpCommandRow(command: commands[index].0, description: commands[index].1)
                    if index < commands.count - 1 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.06))
                            .frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.64))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private var agentRules: some View {
        VStack(alignment: .leading, spacing: 10) {
            HelpSectionHeader(title: "Rules the agent should follow", symbol: "checkmark.shield.fill")
            HelpBullet(symbol: "lock.fill", color: Color(nsColor: .systemBlue), text: "Never edit the SQLite file directly. The CLI validates the change, records it in the task's history, and sends the update in one step.")
            HelpBullet(symbol: "eye.fill", color: Color(nsColor: .systemPurple), text: "The app is a viewer. Tasks, statuses, and answers are never edited in the app; questions and their answers happen in the harness.")
            HelpBullet(symbol: "person.fill", color: Color(nsColor: .systemGreen), text: "Only record --actor human when the human actually answered. An agent must not answer its own blocking question.")
            HelpBullet(symbol: "checkmark.seal.fill", color: Color(nsColor: .systemGreen), text: "Record verification evidence with note before moving a task to done. A recoverable error stays in working; move a task to error only when work is actually stopped.")
            HelpBullet(symbol: "shippingbox.fill", color: Color(nsColor: .systemBlue), text: "Release is planning metadata, not a status. Postpone out-of-scope features with --release v2 and status deferred.")
            HelpBullet(symbol: "arrow.triangle.2.circlepath", color: Color(nsColor: .systemBlue), text: "If a project folder is missing, never run init for it or search the disk or Trash. Check projects --json, look only in the recorded parent folder for a likely renamed sibling, ask what happened and whether to delete the database and sidebar item; act only after the user's answer. The app never repairs the reference itself.")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
            Text("For the complete command list, run the CLI's help command. The Kanbug repository also contains AGENTS.md for agents and architecture.md for the design.")
                .kanbugFont(size: 11.5)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}

private struct HelpSectionHeader: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .kanbugFont(size: 13, weight: .semibold)
                .foregroundStyle(Color(nsColor: .systemBlue))
                .frame(width: 18)
            Text(title)
                .kanbugFont(size: 20, weight: .bold, design: .rounded)
        }
    }
}

private struct HelpFactCard: View {
    let label: String
    let value: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .kanbugFont(size: 9, weight: .bold)
                Text(label)
                    .kanbugFont(size: 9, weight: .bold)
                    .tracking(0.8)
            }
            .foregroundStyle(color)
            Text(value)
                .kanbugFont(size: 10.5, design: .monospaced)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.74))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(color.opacity(0.16), lineWidth: 1)
        )
    }
}

private struct HelpParagraph: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .kanbugFont(size: 13.5)
            .lineSpacing(3)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HelpBullet: View {
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .kanbugFont(size: 11, weight: .semibold)
                .foregroundStyle(color)
                .frame(width: 17)
                .padding(.top, 1)
            Text(text)
                .kanbugFont(size: 13)
                .lineSpacing(2.5)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HelpStepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .kanbugFont(size: 11, weight: .bold, design: .rounded)
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color(nsColor: .systemBlue)))
            Text(text)
                .kanbugFont(size: 13)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }
}

private struct HelpCommandRow: View {
    let command: String
    let description: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(command)
                .kanbugFont(size: 11, design: .monospaced)
                .foregroundStyle(Color(nsColor: .systemBlue))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(description)
                .kanbugFont(size: 11.5)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 255, alignment: .trailing)
        }
        .padding(.vertical, 8)
    }
}
