import KalicoCore
import SwiftUI

@main
struct KalicoApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var model = KalicoModel()
    @State private var preferences = Preferences()

    init() {
        #if DEBUG
        DebugPerform.runWhenAsked()
        #endif
    }

    var body: some Scene {
        Window("Kalicat", id: "main") {
            RootView(model: model)
                .frame(minWidth: 900, minHeight: 480)
                .followsUpdates(model)
                .look(preferences)
        }
        .defaultSize(width: 1280, height: 760)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                UpdateCommand(updates: model.updates)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Configurações…") { model.settingsPage = .general }
                    .keyboardShortcut(",")
                    .disabled(model.isOnboarding)
            }
            CommandGroup(after: .textEditing) {
                SearchJobsCommand()
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(Screen.allCases.enumerated()), id: \.element) { index, screen in
                    Button(screen.title) { model.screen = screen }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                .disabled(model.isOnboarding)
                Divider()
            }
        }
    }
}

private struct RootView: View {
    let model: KalicoModel

    var body: some View {
        Group {
            if model.isOnboarding {
                WelcomeView(model: model)
            } else {
                MainWindow(model: model)
            }
        }
        .overlay {
            if model.isOpening {
                OpeningView(isReady: model.isOnboarding || model.hasFirstAnswer) { model.isOpening = false }
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.35), value: model.isOpening)
    }
}
