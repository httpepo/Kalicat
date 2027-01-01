import SwiftUI

struct Toast: Equatable {
    var symbol = "checkmark.circle"
    let text: String
    var undo: Undo?

    fileprivate var isLong: Bool {
        text.count > 80
    }

    struct Undo: Equatable {
        let act: @MainActor () -> Void
        private let id = UUID()

        init(_ act: @escaping @MainActor () -> Void) {
            self.act = act
        }

        static func == (one: Self, other: Self) -> Bool {
            one.id == other.id
        }
    }
}

@MainActor
@Observable
final class Toaster {
    private(set) var toast: Toast?

    func show(_ toast: Toast) {
        self.toast = toast
    }

    func dismiss() {
        toast = nil
    }
}

extension View {
    func toasts(_ toaster: Toaster) -> some View {
        modifier(ToastLayer(toaster: toaster))
    }
}

private struct ToastLayer: ViewModifier {
    private static let stay = Duration.seconds(4)
    private static let stayWithUndo = Duration.seconds(10)

    let toaster: Toaster

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = toaster.toast {
                    ToastView(toast: toast, dismiss: toaster.dismiss)
                        .padding(.bottom, 22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.lid(0.35), value: toaster.toast)
            .task(id: toaster.toast) {
                guard let toast = toaster.toast else { return }
                AccessibilityNotification.Announcement(toast.text).post()
                guard
                    (try? await Task.sleep(for: toast.undo == nil ? Self.stay : Self.stayWithUndo)) != nil,
                    toaster.toast == toast
                else { return }
                toaster.dismiss()
            }
    }
}

private struct ToastView: View {
    private static let shape = RoundedRectangle(cornerRadius: 22)

    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: toast.symbol)
                .symbolSize(14)
                .foregroundStyle(.accentText)
                .accessibilityHidden(true)
            Text(toast.text)
                .lettering(.name, toast.isLong ? .regular : .semibold)
                .foregroundStyle(.title)
                .fixedSize(horizontal: false, vertical: true)
            if let undo = toast.undo {
                Button("Desfazer") {
                    undo.act()
                    dismiss()
                }
                .buttonStyle(.pill(.secondary, .small))
                .keyboardShortcut("z")
            }
        }
        .padding(.horizontal, toast.isLong ? 18 : 16)
        .padding(.vertical, 10)
        .frame(minHeight: 40)
        .background(.raised, in: Self.shape)
        .overlay { Self.shape.strokeBorder(.lineStrong) }
        .frame(maxWidth: 560)
        .accessibilityElement(children: .contain)
    }
}
