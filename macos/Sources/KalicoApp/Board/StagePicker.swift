import KalicoCore
import SwiftUI

struct StagePicker: View {
    @Binding var stage: Board.Column

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Board.Column.allCases) { column in
                Button {
                    stage = column
                } label: {
                    StageLabel(column: column, isChosen: column == stage)
                }
                .buttonStyle(.row(radius: 10, isSelected: column == stage, hover: .raised))
                .accessibilityAddTraits(column == stage ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Etapa")
    }
}

private struct StageLabel: View {
    let column: Board.Column
    let isChosen: Bool
    @Environment(\.isRowHovered) private var isHovered

    var body: some View {
        VStack(spacing: 6) {
            Eye(mood: column.mood)
                .frame(width: 24, height: 24)
            Text(column.title)
                .lettering(.detail, isChosen ? .semibold : .medium)
                .foregroundStyle(isChosen || isHovered ? .title : .textMuted)
                .fixedSize()
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(minWidth: 0, maxWidth: .infinity)
    }
}

extension Board.Column {
    var mood: EyeMood {
        switch self {
        case .sent: .open(0.24)
        case .confirmed: .open(0.48)
        case .interview: .open(0.74)
        case .offer: .open(1)
        case .closed: .asleep
        }
    }
}
