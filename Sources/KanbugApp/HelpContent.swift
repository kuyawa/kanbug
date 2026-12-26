import Foundation
import KanbugCore

enum HelpContent {
    static let projectPlaceholder = "<PROJECT_FOLDER>"

    static var cliPath: String {
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/kanbug")
            .path
        if FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        return "/Applications/Kanbug.app/Contents/Helpers/kanbug"
    }

    static var quotedCLIPath: String {
        "\"\(cliPath)\""
    }

    static var abbreviatedProjectsPath: String {
        let path = KanbugProject.projectsDirectoryURL.path
        let home = KanbugProject.userHomeDirectoryURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }

    static func starterPrompt(cliPath: String = HelpContent.cliPath) -> String {
        let cli = "\"\(cliPath)\""
        let project = "\"<PROJECT_FOLDER>\""
        return """
        Use Kanbug as the task tracker for \(project).

        CLI: \(cliPath)
        Database folder: \(KanbugProject.projectsDirectoryURL.path)
        Kanbug keeps the database in its Application Support folder. This folder is the project reference.

        Global options (--project, --actor) go before the command. Always pass the project explicitly:
        \(cli) --project \(project) <command>

        If no Kanbug database matches this project folder and none is dangling, initialize it once:
        \(cli) --project \(project) init --name "<PROJECT_NAME>" --prefix "<PROJECT_PREFIX>"

        Before initializing, check \(cli) projects --json. If no record matches this folder but a record has projectPathExists=false, do not init and do not search the disk or Trash. Check only the recorded parent folder for a likely renamed sibling, then ask me whether I moved or renamed that folder there, moved it out of scope, or deleted it. If I give a new location, ask me for the new project name, then run:
        \(cli) --project <PROJECT_UUID> set-path \(project) --name "<NEW_PROJECT_NAME>"
        That updates the path, display name, and database directory. Do not change the UUID, task keys, or task data. If I confirm the folder was deleted and ask to remove its database and sidebar item, run:
        \(cli) --project <PROJECT_UUID> delete-project --confirm
        Only when no database matches and none is dangling, run init.

        Then inspect existing work with list and show, and break my request into tasks with add. Move an item to working when you start it. Record verification with note before moving it to done. Record recoverable failures with note --kind error and keep working; use move error only when you are actually stopped. Use ask ... --blocking only when you cannot continue, then wait for my answer. Record my real reply with --actor human answer <question-id> "..." and never answer your own questions. Use add ... --release v2 --status deferred for out-of-scope ideas.

        Never edit the database directly and never try to edit tasks in the app. Run \(cli) help or \(cli) --project \(project) doctor when unsure.
        """
    }
}
