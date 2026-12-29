import SwiftUI

/// The quiet way to the day's to-dos: violet with a number while something is open, neutral with a
/// check otherwise.
struct TodoPill: View {
    let count: Int
    /// Another number sends the light across once.
    var glints = 0
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var isOpen: Bool { count > 0 }

    var body: some View {
        Button(action: action) {
            KeyframeAnimator(initialValue: Glint(), trigger: glints) { glint in
                label(glint)
            } keyframes: { _ in
                // One movement: the light enters softly, reaches the number, and the number answers.
                KeyframeTrack(\.travel) {
                    CubicKeyframe(0, duration: 0.02)
                    CubicKeyframe(0.42, duration: 0.42)
                    CubicKeyframe(1, duration: 0.6)
                }
                KeyframeTrack(\.light) {
                    CubicKeyframe(1, duration: 0.3)
                    LinearKeyframe(1, duration: 0.36)
                    CubicKeyframe(0, duration: 0.38)
                }
                KeyframeTrack(\.rim) {
                    CubicKeyframe(1, duration: 0.6)
                    CubicKeyframe(0, duration: 0.75)
                }
                KeyframeTrack(\.answer) {
                    LinearKeyframe(0, duration: 0.52)
                    CubicKeyframe(1, duration: 0.24)
                    SpringKeyframe(0, duration: 0.59, spring: .init(duration: 0.42, bounce: 0.22))
                }
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PillPress())
        // Larger text would push the title off the page. The number stays readable at this size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(.smooth(duration: 0.45), value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("To-dos")
        .accessibilityValue(isOpen ? "\(count) offen" : "Nichts offen")
        .accessibilityAction { action() }
        .accessibilityIdentifier("todos")
    }

    /// Where the light is, all from 0 to 1. At rest everything is 0.
    private struct Glint {
        var travel: Double = 0
        var light: Double = 0
        var rim: Double = 0
        var answer: Double = 0
    }

    private func label(_ glint: Glint) -> some View {
        // Without movement only the rim brightens for a moment.
        let answer = reducesMotion ? 0 : glint.answer
        return HStack(spacing: 8) {
            Text("To-dos")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOpen ? Color.todoText : .secondary)
            badge(answer)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 36)
        .background { surface(glint) }
    }

    private func badge(_ answer: Double) -> some View {
        ZStack {
            if isOpen {
                Text("\(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(Color.todoBadgeText)
                    .transition(.blurReplace)
            } else {
                Image(systemName: "checkmark")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .transition(.blurReplace)
            }
        }
        .font(.footnote.weight(.bold))
        .padding(.horizontal, 7)
        .frame(minWidth: 24, minHeight: 24)
        .background {
            Capsule()
                .fill(isOpen ? AnyShapeStyle(Color.todoBadge) : AnyShapeStyle(.fill.tertiary))
                .overlay { Capsule().fill(.white.opacity(0.5 * answer)) }
                .shadow(color: Color.todoGlow.opacity(0.75 * answer), radius: 7)
        }
        .scaleEffect(1 + 0.09 * answer)
    }

    private func surface(_ glint: Glint) -> some View {
        ZStack {
            Capsule().fill(.fill.quaternary)
            Capsule()
                .fill(LinearGradient(colors: [.todoSurfaceTop, .todoSurfaceBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color.todoGlow.opacity(0.16 + 0.22 * glint.rim), radius: 9, y: 2)
                .opacity(isOpen ? 1 : 0)
            if !reducesMotion, glint.light > 0 { band(glint).clipShape(.capsule) }
            Capsule()
                .strokeBorder(isOpen ? Color.todoRim.opacity(0.48 + 0.4 * glint.rim) : Color.primary.opacity(0.07), lineWidth: 1)
        }
    }

    /// A slanted band of light with soft edges.
    private func band(_ glint: Glint) -> some View {
        GeometryReader { area in
            let width: CGFloat = 62
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(0.1), location: 0.25),
                    .init(color: .white.opacity(0.42), location: 0.55),
                    .init(color: .white.opacity(0.08), location: 0.8),
                    .init(color: .white.opacity(0), location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: width, height: area.size.height * 2)
            .rotationEffect(.degrees(20))
            .position(x: -width + (area.size.width + 2 * width) * glint.travel, y: area.size.height / 2)
            .opacity(glint.light)
        }
        .allowsHitTesting(false)
    }
}

private struct PillPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.2), value: configuration.isPressed)
    }
}

extension Color {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }

    static let todoSurfaceTop = adaptive(0xEAE7FF, 0x353058)
    static let todoSurfaceBottom = adaptive(0xDFDDFC, 0x252448)
    static let todoRim = adaptive(0x7D78E8, 0x9793FF)
    static let todoGlow = adaptive(0x6C66F0, 0x8D87FF)
    static let todoText = adaptive(0x2E2A6B, 0xF0EFFF)
    static let todoBadge = adaptive(0x5B55D6, 0xBAB3FF)
    static let todoBadgeText = adaptive(0xFFFFFF, 0x171536)
}

#Preview("Pille – antippen für das Licht") {
    @Previewable @State var glints = 0
    VStack(spacing: 24) {
        TodoPill(count: 3, glints: glints) { glints += 1 }
        TodoPill(count: 24, glints: glints) { glints += 1 }
        TodoPill(count: 0) {}
    }
    .padding(40)
}
