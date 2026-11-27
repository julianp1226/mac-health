import SwiftUI

struct AskPanel: View {
    @ObservedObject var model: HealthModel
    @StateObject private var insights = Insights()
    private let unavailableReason = Insights.unavailableReason

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let unavailableReason {
                Label(unavailableReason, systemImage: "sparkles")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                questionField
                if !insights.question.isEmpty {
                    Divider()
                    reply
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).fill(Layout.cardFill))
    }

    private var questionField: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            TextField("Ask about this Mac…", text: $insights.draft)
                .textFieldStyle(.plain)
                .font(.callout)
                .onSubmit { ask(insights.draft) }
            Button {
                ask(insights.draft)
            } label: {
                Image(systemName: "arrow.up.circle.fill").imageScale(.large)
            }
            .buttonStyle(.plain)
            .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.5))
            .disabled(!canSend)
            .clickable(canSend)
            .accessibilityLabel("Ask")
        }
    }

    @ViewBuilder
    private var reply: some View {
        Text(insights.question)
            .font(.caption)
            .foregroundStyle(.secondary)
        if let problem = insights.problem {
            Text(problem)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        } else if insights.answer.isEmpty {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Thinking…").font(.callout).foregroundStyle(.secondary)
            }
        } else {
            Text(formatted(insights.answer))
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var canSend: Bool {
        !insights.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !insights.isAnswering
    }

    private func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !insights.isAnswering else { return }
        insights.draft = ""
        insights.ask(question, state: model.state, issues: model.issues, history: model.history)
    }

    private func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
