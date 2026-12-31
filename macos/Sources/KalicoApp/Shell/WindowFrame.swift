import SwiftUI

extension View {
    func windowFrame() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.window)
            .ignoresSafeArea()
            .containerBackground(.window, for: .window)
            .toolbar {
                ToolbarItem {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .windowToolbarFullScreenVisibility(.onHover)
    }
}
