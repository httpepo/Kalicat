import AppKit
import SwiftUI

struct PastDayField: NSViewRepresentable {
    @Binding var day: Date
    @Environment(\.textScale) private var scale

    func makeCoordinator() -> Coordinator {
        Coordinator(day: $day)
    }

    func makeNSView(context: Context) -> NSDatePicker {
        let field = NSDatePicker()
        field.datePickerStyle = .textField
        field.datePickerElements = .yearMonthDay
        field.presentsCalendarOverlay = true
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.target = context.coordinator
        field.action = #selector(Coordinator.choose)
        return field
    }

    func updateNSView(_ field: NSDatePicker, context: Context) {
        context.coordinator.day = $day
        field.font = .systemFont(ofSize: 13 * scale)
        field.maxDate = .now
        field.dateValue = day
    }

    @MainActor
    final class Coordinator: NSObject {
        var day: Binding<Date>

        init(day: Binding<Date>) {
            self.day = day
        }

        @objc func choose(_ field: NSDatePicker) {
            day.wrappedValue = field.dateValue
        }
    }
}
