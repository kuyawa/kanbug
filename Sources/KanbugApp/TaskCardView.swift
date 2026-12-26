import SwiftUI
import KanbugCore

struct TaskCardView: View {
    let task: KanbugTask
    let onSelect: () -> Void

    @State private var isHovering = false

    private var openQuestions: [KanbugQuestion] { task.openQuestions }
    private var hasOpenBlockingQuestion: Bool {
        openQuestions.contains(where: \.blocking)
    }
    private var hasMetaRow: Bool {
        task.release != nil || task.priority != .normal || !openQuestions.isEmpty
    }

    var body: some View {
        Button(action: onSelect) {
            cardContent
        }
        .buttonStyle(.plain)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help("Open details for \(task.key)")
        .accessibilityLabel("\(task.key), \(task.title), \(task.status.columnTitle)")
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(task.key)
                    .kanbugFont(size: 10.5, weight: .bold, design: .monospaced)
                    .foregroundStyle(task.status.accent)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Image(systemName: task.kind.symbolName)
                        .kanbugFont(size: 8.5, weight: .semibold)
                    Text(task.kind.displayName)
                        .kanbugFont(size: 9.5, weight: .medium)
                }
                .foregroundStyle(.secondary)
            }

            Text(task.title)
                .kanbugFont(size: 13, weight: .semibold, design: .rounded)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let error = task.lastErrorEvent {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .kanbugFont(size: 8.5)
                        .padding(.top, 1)
                    Text(error.message)
                        .kanbugFont(size: 10.5)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color(nsColor: .systemOrange))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .systemOrange).opacity(0.09))
                )
            }

            if hasMetaRow {
                HStack(spacing: 5) {
                    if let release = task.release {
                        MetaChip(text: release.displayName, color: Color(nsColor: .systemBlue))
                    }
                    if task.priority != .normal {
                        MetaChip(
                            text: task.priority.displayName.uppercased(),
                            color: task.priority.accent
                        )
                    }
                    Spacer(minLength: 2)
                    if !openQuestions.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "questionmark.bubble.fill")
                                .kanbugFont(size: 9)
                            Text("\(openQuestions.count)")
                                .kanbugFont(size: 10, weight: .semibold, design: .rounded)
                        }
                        .foregroundStyle(
                            hasOpenBlockingQuestion
                                ? Color(nsColor: .systemPurple)
                                : Color.secondary
                        )
                        .help("\(openQuestions.count) open question\(openQuestions.count == 1 ? "" : "s")")
                    }
                }
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 11)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(isHovering ? 0.99 : 0.90))
        )
        .overlay(alignment: .leading) {
            Capsule()
                .fill(task.status.accent.opacity(0.88))
                .frame(width: 3)
                .padding(.vertical, 9)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isHovering
                        ? task.status.accent.opacity(0.42)
                        : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
        .shadow(
            color: .black.opacity(isHovering ? 0.12 : 0.045),
            radius: isHovering ? 7 : 3,
            y: isHovering ? 3 : 1
        )
    }
}

struct MetaChip: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .kanbugFont(size: 9, weight: .bold, design: .rounded)
            .tracking(0.35)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(color.opacity(0.11)))
    }
}
