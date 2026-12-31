import AppKit
import KalicoCore
import SwiftUI

extension View {
    func savesResumeBeforeClosing(_ resume: ResumeModel, model: KalicoModel) -> some View {
        modifier(SavesBeforeClosing(resume: resume, model: model))
    }
}

private struct SavesBeforeClosing: ViewModifier {
    private static let question = "Salvar as alterações do currículo?"
    private static let warning = "Se você descartar, elas se perdem."

    private enum Answer {
        case save
        case discard
    }

    let resume: ResumeModel
    let model: KalicoModel
    @State private var isAsking = false
    @State private var answer: Answer?

    func body(content: Content) -> some View {
        content
            .background { CloseGate(ask: resume.hasChanges ? { isAsking = true } : nil) }
            .sheet(isPresented: $isAsking, onDismiss: act) {
                Dialog(title: Self.question, message: Self.warning) {
                    Button("Cancelar", role: .cancel) { isAsking = false }
                        .buttonStyle(.pill(.quiet))
                        .keyboardShortcut(.cancelAction)
                    Button("Descartar") { close(with: .discard) }
                        .buttonStyle(.pill())
                        .keyboardShortcut("d")
                    Button("Salvar") { close(with: .save) }
                        .buttonStyle(.pill(.primary))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .dismissalConfirmationDialog(Self.question, shouldPresent: resume.hasChanges) {
                Button("Salvar", role: .cancel, action: save)
                    .keyboardShortcut(.defaultAction)
                Button("Descartar", role: .cancel, action: discard)
                    .keyboardShortcut("d")
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(Self.warning)
            }
    }

    private func close(with answer: Answer) {
        self.answer = answer
        isAsking = false
    }

    private func act() {
        switch answer {
        case .save: save()
        case .discard: discard()
        case nil: break
        }
        answer = nil
    }

    private func save() {
        Task {
            await resume.save()
            if resume.hasChanges {
                model.screen = .resume
            } else {
                NSApplication.shared.terminateOutsideTheCurrentTask()
            }
        }
    }

    private func discard() {
        resume.discardChanges()
        NSApplication.shared.terminateOutsideTheCurrentTask()
    }
}

private struct CloseGate: NSViewRepresentable {
    let ask: (() -> Void)?

    func makeNSView(context _: Context) -> GateView {
        GateView()
    }

    func updateNSView(_ view: GateView, context _: Context) {
        view.gate.ask = ask
        view.stand()
    }

    final class GateView: NSView {
        let gate = Gate()

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if let old = self.window, old.delegate === gate {
                old.delegate = gate.owner
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stand()
        }

        func stand() {
            guard let window, window.delegate !== gate else { return }
            gate.owner = window.delegate
            window.delegate = gate
        }
    }

    final class Gate: NSObject, NSWindowDelegate {
        weak var owner: (any NSWindowDelegate)?
        var ask: (() -> Void)?

        func windowShouldClose(_ window: NSWindow) -> Bool {
            if let ask {
                ask()
                return false
            }
            return owner?.windowShouldClose?(window) ?? true
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || owner?.responds(to: selector) == true
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            owner?.responds(to: selector) == true ? owner : super.forwardingTarget(for: selector)
        }
    }
}
