import SwiftUI

/// Hands the running value of an animation to its content, frame by frame. Everything derived from
/// this one value stays in step, also when the animation is reversed halfway.
struct Morph<Content: View>: View, Animatable {
    var progress: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View { content(progress) }
}

/// One label turning into another: 0 shows the first, 1 the second. Halfway they change places, so
/// there is always exactly one of them, never none. The size belongs to `showsSecond` at once and is
/// animated by the system. So touches and VoiceOver find the button where it is going to be.
struct MorphingLabel<First: View, Second: View>: View {
    let progress: CGFloat
    let showsSecond: Bool
    @ViewBuilder let first: First
    @ViewBuilder let second: Second

    @State private var firstWidth: CGFloat = 0
    @State private var secondWidth: CGFloat = 0

    /// By how much a label may use up its own margins before it has to shrink.
    private let squeeze: CGFloat = 16

    var body: some View {
        MorphingLayout(showsSecond: showsSecond) {
            side(first, isShown: progress < 0.5, width: $firstWidth)
            side(second, isShown: progress >= 0.5, width: $secondWidth)
        }
    }

    private func side(_ label: some View, isShown: Bool, width: Binding<CGFloat>) -> some View {
        label
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.wrappedValue = $0 }
            .scaleEffect(scale(width.wrappedValue))
            // Softens the moment of the change.
            .blur(radius: 1.5 * max(0, 1 - abs(progress - 0.5) / 0.3))
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(!isShown)
    }

    /// The longer label fits into the capsule while that is still growing.
    private func scale(_ width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        let available = firstWidth + (secondWidth - firstWidth) * progress + squeeze
        return min(1, max(0.1, available / width))
    }
}

private struct MorphingLayout: Layout {
    let showsSecond: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[showsSecond ? 1 : 0].sizeThatFits(.unspecified)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}
