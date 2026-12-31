import SwiftUI

struct ScreenHeader<Middle: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let middle: Middle
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .lettering(.title)
                .foregroundStyle(.title)
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
            middle
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
        }
    }
}

extension ScreenHeader where Middle == EmptyView {
    init(title: String, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, middle: { EmptyView() }, trailing: trailing)
    }
}
