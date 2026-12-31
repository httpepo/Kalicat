import SwiftUI

@main
struct KalicoApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var model = KalicoModel()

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
        }
        .defaultSize(width: 1280, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                UpdateCommand(updates: model.updates)
            }
        }
    }
}

private struct RootView: View {
    let model: KalicoModel

    var body: some View {
        if model.isReady {
            MainWindow(model: model)
        } else {
            WelcomeView(model: model)
        }
    }
}
