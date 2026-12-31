import KalicoCore
import SwiftUI

extension QuantityStepper {
    static let settingWidth: CGFloat = 64

    init(_ title: String, _ quantity: Quantity, text: String, set: @escaping (Int) -> Void) {
        self.init(
            title: title, text: text, width: Self.settingWidth,
            lower: quantity.lower.map { value in { set(value) } },
            raise: quantity.higher.map { value in { set(value) } },
        )
    }
}

extension SettingsModel {
    func binding(_ value: Bool, _ change: @escaping (Bool) -> SettingChange) -> Binding<Bool> {
        Binding(get: { value }, set: { self.change(change($0)) })
    }
}

extension View {
    func tellsRefusal(of subject: SettingChange.Subject) -> some View {
        modifier(SettingRefusal(subject: subject))
    }

    func underRowText() -> some View {
        padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
    }
}

private struct SettingRefusal: ViewModifier {
    let subject: SettingChange.Subject
    @Environment(SettingsModel.self) private var settings

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            if let refusal = settings.refusal, refusal.change.subject == subject {
                ProblemNote(title: "A mudança não foi salva.", reason: refusal.error.explanation)
                    .underRowText()
            }
        }
    }
}

struct ProblemNote: View {
    let title: String
    var reason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .lettering(.support)
                .foregroundStyle(.danger)
            if let reason {
                EngineMessage(reason)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { AccessibilityNotification.Announcement(title).post() }
    }
}
