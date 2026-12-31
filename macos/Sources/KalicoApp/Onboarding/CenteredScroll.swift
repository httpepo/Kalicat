import SwiftUI

struct CenteredScroll<Content: View>: View {
    private static var fade: CGFloat { 16 }

    let page: Int?
    let margins: CGSize
    @ViewBuilder let content: Content
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        GeometryReader { area in
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 0) { content }
                        .padding(.vertical, margins.height)
                        .padding(.horizontal, margins.width)
                        .frame(maxWidth: .infinity, minHeight: area.size.height)
                }
                .scrollPosition($position)
                .scrollBounceBehavior(.basedOnSize)
                .environment(\.scroller, scroller)
            }
        }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fade)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fade)
            }
        }
        .onChange(of: page) { position.scrollTo(edge: .top) }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var scroller: ScrollViewProxy?
}

extension View {
    func revealed(when isWanted: Bool) -> some View {
        revealed(by: isWanted ? isWanted : nil)
    }

    func revealed(by reason: (some Equatable)?) -> some View {
        modifier(Revealed(reason: reason))
    }
}

private struct Revealed<Reason: Equatable>: ViewModifier {
    private static var room: CGFloat { 20 }

    let reason: Reason?
    @Environment(\.scroller) private var scroller
    @Namespace private var place

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .id(place)
                    .padding(.vertical, -Self.room)
            }
            .onChange(of: reason, initial: true) {
                if reason != nil {
                    Task { scroller?.scrollTo(place) }
                }
            }
    }
}
