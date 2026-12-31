import KalicoCore
import SwiftUI

extension View {
    func tellsRefusal(of subject: SettingChange.Subject) -> some View {
        modifier(SettingRefusal(subject: subject))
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
                    .padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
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
