import AppKit
import SwiftUI

struct FirstClickButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @Environment(\.buttonRepeatBehavior) private var repeats

    var body: some View {
        Button(role: configuration.role) {
            if repeats == .enabled || !NSApplication.shared.isSecondClick {
                configuration.trigger()
            }
        } label: {
            configuration.label
        }
    }
}

extension NSApplication {
    var isSecondClick: Bool {
        currentEvent.map { $0.type == .leftMouseUp && $0.clickCount > 1 } ?? false
    }
}
