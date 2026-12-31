import AppKit
import SwiftUI

struct CopyButton: View {
    private static let confirmation = Duration.seconds(2.2)

    let title: String
    let text: String
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copiado" : title) {
            NSPasteboard.general.clearContents()
            isCopied = NSPasteboard.general.setString(text, forType: .string)
        }
        .task(id: isCopied) {
            guard isCopied else { return }
            AccessibilityNotification.Announcement("Copiado").post()
            try? await Task.sleep(for: Self.confirmation)
            isCopied = false
        }
    }
}
