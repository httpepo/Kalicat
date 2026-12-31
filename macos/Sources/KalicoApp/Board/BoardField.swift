import SwiftUI

struct BoardField<Content: View>: View {
    let title: String
    var spacing: CGFloat = 6
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(title)
                .lettering(.support, .semibold)
                .foregroundStyle(.textSecondary)
                .accessibilityHidden(true)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
