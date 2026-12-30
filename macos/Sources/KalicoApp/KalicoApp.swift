import SwiftUI

@main
struct KalicoApp: App {
    @State private var model = KalicoModel()

    init() {
        #if DEBUG
        DebugPerform.runWhenAsked()
        #endif
    }

    var body: some Scene {
        Window("Kalico", id: "main") {
            RootView(model: model)
                .frame(minWidth: 900, minHeight: 480)
        }
        .defaultSize(width: 1000, height: 720)
        .windowResizability(.contentMinSize)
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
