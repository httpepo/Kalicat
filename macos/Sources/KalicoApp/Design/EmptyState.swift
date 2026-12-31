import SwiftUI

struct EmptyState<Actions: View>: View {
    let mood: EyeMood
    let title: String
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 18) {
            Cat(mood: mood)
                .frame(width: 150)
            VStack(spacing: 6) {
                Text(title)
                    .lettering(.title)
                    .foregroundStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                    .textSelection(.enabled)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 340)
            actions
                .buttonStyle(.pill())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(mood: EyeMood, title: String, text: String) {
        self.init(mood: mood, title: title, text: text, actions: { EmptyView() })
    }
}
