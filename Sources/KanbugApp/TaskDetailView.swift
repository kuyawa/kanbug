import SwiftUI
import KanbugCore

struct TaskDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let selection: TaskDetailSelection

    private var task: KanbugTask? { model.task(for: selection) }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            if let task {
                detailContent(task)
            } else {
                unavailableContent
            }
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 580, idealHeight: 760)
    }

    private func detailContent(_ task: KanbugTask) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                detailHeader(task)
                dateFacts(task)

                if !task.body.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        DetailSectionHeading(title: "DETAILS")
                        MarkdownBody(text: task.body)
                            .padding(15)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.032))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
                            )
                    }
                }

                questionsSection(task)
                historySection(task)
            }
            .padding(.horizontal, 30)
            .padding(.top, 25)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detailHeader(_ task: KanbugTask) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 11) {
                Text(task.key)
                    .kanbugFont(size: 12, weight: .bold, design: .monospaced)
                    .foregroundStyle(task.status.accent)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    DetailBadge(
                        text: task.status.columnTitle,
                        symbol: task.status.symbolName,
                        color: task.status.accent
                    )
                    DetailBadge(
                        text: task.kind.displayName.uppercased(),
                        symbol: task.kind.symbolName,
                        color: Color(nsColor: .secondaryLabelColor)
                    )
                    if let release = task.release {
                        DetailBadge(
                            text: release.displayName,
                            symbol: "shippingbox.fill",
                            color: Color(nsColor: .systemBlue)
                        )
                    }
                    DetailBadge(
                        text: task.priority.displayName.uppercased(),
                        symbol: "flag.fill",
                        color: task.priority.accent
                    )
                }

                Text(task.title)
                    .kanbugFont(size: 25, weight: .bold, design: .rounded)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .kanbugFont(size: 11, weight: .bold)
                    .frame(width: 27, height: 27)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Close")
            .accessibilityLabel("Close task details")
        }
    }

    private func dateFacts(_ task: KanbugTask) -> some View {
        HStack(alignment: .top, spacing: 28) {
            DateFact(label: "CREATED", value: task.createdAt)
            DateFact(label: "LAST UPDATED", value: task.updatedAt)
            if let completedAt = task.completedAt {
                DateFact(label: "COMPLETED", value: completedAt)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private func questionsSection(_ task: KanbugTask) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            DetailSectionHeading(
                title: "QUESTIONS & ANSWERS",
                trailing: task.questions.isEmpty ? nil : "\(task.questions.count)"
            )

            if task.questions.isEmpty {
                DetailEmptyLine("No questions recorded for this issue.")
            } else {
                ForEach(task.questions) { question in
                    QuestionCard(question: question)
                }
            }
        }
    }

    private func historySection(_ task: KanbugTask) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            DetailSectionHeading(
                title: "HISTORY",
                trailing: task.events.isEmpty ? nil : "\(task.events.count) events"
            )

            if task.events.isEmpty {
                DetailEmptyLine("No history has been recorded for this issue.")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(task.events) { event in
                        HistoryRow(event: event)
                    }
                }
                .padding(.horizontal, 3)
            }
        }
    }

    private var unavailableContent: some View {
        VStack(spacing: 14) {
            Image(systemName: "questionmark.folder")
                .kanbugFont(size: 30, weight: .medium)
                .foregroundStyle(.secondary)
            Text("This issue is no longer in the current snapshot")
                .kanbugFont(size: 19, weight: .semibold, design: .rounded)
            Text("The task may have been removed from the database.")
                .kanbugFont(size: 13)
                .foregroundStyle(.secondary)
            Button("Close") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .padding(.top, 4)
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DetailBadge: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .kanbugFont(size: 8.5, weight: .bold)
            Text(text)
                .kanbugFont(size: 9.5, weight: .bold)
                .tracking(0.45)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(color.opacity(0.11)))
    }
}

private struct DateFact: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .kanbugFont(size: 8.5, weight: .bold)
                .tracking(0.8)
                .foregroundStyle(.tertiary)
            Text(DisplayFormat.dateTime(value))
                .kanbugFont(size: 11.5)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DetailSectionHeading: View {
    let title: String
    let trailing: String?

    init(title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .kanbugFont(size: 10.5, weight: .bold)
                .tracking(0.85)
                .foregroundStyle(.secondary)
            Rectangle()
                .fill(Color.primary.opacity(0.075))
                .frame(height: 1)
            if let trailing {
                Text(trailing)
                    .kanbugFont(size: 10.5, weight: .medium)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

private struct DetailEmptyLine: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .kanbugFont(size: 12.5)
            .foregroundStyle(.tertiary)
            .padding(.vertical, 4)
    }
}

private struct MarkdownBody: View {
    let text: String

    var body: some View {
        Group {
            if let attributed = try? AttributedString(markdown: text) {
                Text(attributed)
            } else {
                Text(text)
            }
        }
        .kanbugFont(size: 13.5)
        .lineSpacing(3)
        .foregroundStyle(.primary)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct QuestionCard: View {
    let question: KanbugQuestion

    private var stateColor: Color {
        switch question.state {
        case .answered: return Color(nsColor: .systemGreen)
        case .withdrawn: return Color(nsColor: .secondaryLabelColor)
        case .open:
            return question.blocking ? Color(nsColor: .systemPurple) : Color(nsColor: .systemBlue)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(question.key)
                    .kanbugFont(size: 10.5, weight: .bold, design: .monospaced)
                    .foregroundStyle(stateColor)
                if question.blocking {
                    DetailBadge(
                        text: "BLOCKING",
                        symbol: "hand.raised.fill",
                        color: Color(nsColor: .systemPurple)
                    )
                }
                Text(question.state.rawValue.uppercased())
                    .kanbugFont(size: 9, weight: .bold)
                    .tracking(0.5)
                    .foregroundStyle(stateColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(stateColor.opacity(0.09)))
                Spacer(minLength: 3)
                Text(DisplayFormat.relativeDay(question.createdAt))
                    .kanbugFont(size: 10.5)
                    .foregroundStyle(.tertiary)
            }

            Text(question.prompt)
                .kanbugFont(size: 13.5, weight: .medium)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if let answer = question.answer {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.turn.down.right")
                            .kanbugFont(size: 9, weight: .semibold)
                            .foregroundStyle(Color(nsColor: .systemGreen))
                        Text(answer.author)
                            .kanbugFont(size: 11, weight: .semibold)
                        Text("answered")
                            .kanbugFont(size: 10.5)
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: 2)
                        Text(DisplayFormat.relativeDay(answer.createdAt))
                            .kanbugFont(size: 10.5)
                            .foregroundStyle(.tertiary)
                    }
                    Text(answer.body)
                        .kanbugFont(size: 13)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(nsColor: .systemGreen).opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color(nsColor: .systemGreen).opacity(0.14), lineWidth: 1)
                )
            } else if question.state == .withdrawn {
                Text("Withdrawn — this question was closed without an answer.")
                    .kanbugFont(size: 11.5)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "hourglass")
                        .kanbugFont(size: 9.5)
                    Text("Waiting for an answer in the harness.")
                        .kanbugFont(size: 11.5)
                }
                .foregroundStyle(stateColor.opacity(0.9))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.028))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
        )
    }
}

private struct HistoryRow: View {
    let event: KanbugEvent

    private var symbolName: String {
        switch event.type {
        case "task.created": return "plus"
        case "task.status_changed": return "arrow.right"
        case "task.note": return "text.bubble"
        case "task.error": return "exclamationmark.triangle.fill"
        case "question.asked": return "questionmark"
        case "question.answered": return "checkmark"
        case "question.withdrawn": return "minus"
        default: return "circle.fill"
        }
    }

    private var color: Color {
        switch event.type {
        case "task.error": return Color(nsColor: .systemOrange)
        case "task.status_changed": return Color(nsColor: .systemBlue)
        case "question.asked": return Color(nsColor: .systemPurple)
        case "question.answered": return Color(nsColor: .systemGreen)
        case "task.created": return Color(nsColor: .systemGreen)
        default: return Color(nsColor: .secondaryLabelColor)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.11))
                    .frame(width: 24, height: 24)
                Image(systemName: symbolName)
                    .kanbugFont(size: 9, weight: .bold)
                    .foregroundStyle(color)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(event.message)
                    .kanbugFont(size: 12.5, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 4) {
                    Text(event.actor)
                    Text("·")
                    Text(DisplayFormat.dateTime(event.createdAt))
                }
                .kanbugFont(size: 10.5)
                .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}
