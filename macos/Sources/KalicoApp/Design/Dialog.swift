import SwiftUI

struct Dialog<Content: View, Buttons: View>: View {
    let title: String
    var message: String?
    var width: CGFloat = 420
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .lettering(.title)
                    .foregroundStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message)
                        .lettering(.body)
                        .foregroundStyle(.textSecondary)
                        .textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            content
            HStack(spacing: 8) {
                Spacer()
                buttons
            }
        }
        .padding(22)
        .frame(width: width * scale)
        .presentationBackground(.card)
    }
}

extension Dialog where Content == EmptyView {
    init(title: String, message: String? = nil, @ViewBuilder buttons: () -> Buttons) {
        self.init(title: title, message: message, content: { EmptyView() }, buttons: buttons)
    }
}

struct Question: Identifiable {
    let title: String
    let message: String
    let answer: String
    var isDestructive = false
    let act: @MainActor () -> Void

    var id: String {
        title
    }
}

struct Notice: Hashable, Identifiable {
    let title: String
    let message: String

    var id: Self {
        self
    }
}

extension View {
    func asks(_ question: Binding<Question?>) -> some View {
        sheet(item: question) { asked in
            Dialog(title: asked.title, message: asked.message) {
                Button("Cancelar", role: .cancel) { question.wrappedValue = nil }
                    .buttonStyle(.pill())
                    .keyboardShortcut(.cancelAction)
                Button(asked.answer) {
                    question.wrappedValue = nil
                    asked.act()
                }
                .buttonStyle(.pill(asked.isDestructive ? .destructive : .primary))
                .keyboardShortcut(asked.isDestructive ? nil : .defaultAction)
            }
        }
    }

    func tells(_ notice: Binding<Notice?>) -> some View {
        sheet(item: notice) { told in
            Dialog(title: told.title, message: told.message) {
                Button("OK") { notice.wrappedValue = nil }
                    .buttonStyle(.pill(.primary))
                    .keyboardShortcut(.defaultAction)
            }
            .onExitCommand { notice.wrappedValue = nil }
        }
    }
}
