import SwiftUI
import UIKit

/// Where a to-do is written. Underlines the days and times that were understood, without touching the
/// cursor or the keyboard, and saves on Return.
struct TodoField: UIViewRepresentable {
    let placeholder: String
    let text: String
    /// What to underline, in UTF-16.
    let marks: [NSRange]
    @Binding var isFocused: Bool
    var style = UIFont.TextStyle.title3
    var weight = UIFont.Weight.medium
    var maxLines = 3
    var identifier = "todo-title"
    let onChange: (String) -> Void
    /// With the text as it stands at that moment.
    let onReturn: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> FieldView {
        let view = FieldView(frame: .zero, textContainer: nil)
        view.addPlaceholder(placeholder)
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .done
        view.showsVerticalScrollIndicator = false
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = placeholder
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: FieldView, context: Context) {
        context.coordinator.field = self
        let base = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style, compatibleWith: .init(preferredContentSizeCategory: .large)).pointSize, weight: weight)
        let size = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(context.environment.dynamicTypeSize))
        view.show(text, marks: marks, font: UIFontMetrics(forTextStyle: style).scaledFont(for: base, compatibleWith: size))
        view.wantsFocus = isFocused
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: FieldView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let limit = ((view.font?.lineHeight ?? 24) * CGFloat(maxLines)).rounded(.up)
        return CGSize(width: width, height: min(height.rounded(.up), limit))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var field: TodoField

        init(_ field: TodoField) { self.field = field }

        func textViewDidChange(_ textView: UITextView) {
            field.onChange(textView.text)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text.contains(where: \.isNewline) else { return true }
            if text.allSatisfy(\.isNewline) {
                field.onReturn(textView.text)
            } else if let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                      let end = textView.position(from: start, offset: range.length),
                      let place = textView.textRange(from: start, to: end) {
                // Pasted lines become one.
                let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
                textView.replace(place, withText: line)
                textViewDidChange(textView)
            }
            return false
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if !field.isFocused { field.isFocused = true }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            guard field.isFocused else { return }
            // Whoever closes the form or chooses a time takes the wish back right away, before this comes to pass.
            if let view = textView as? FieldView {
                // Off the screen it follows by itself as soon as it is back.
                guard view.window != nil else { return }
                if view.isSettling { return view.followFocusSoon() }
            }
            field.isFocused = false
        }
    }

    final class FieldView: UITextView {
        let placeholder = UILabel()
        private var marks: [NSRange] = []

        /// Taken as soon as the view is on screen.
        ///
        /// Always a moment later: UIKit asks SwiftUI who may be focused next. In the middle of an update
        /// SwiftUI would wait for itself, and the app would stand still for good.
        var wantsFocus = false {
            didSet { if wantsFocus != oldValue { followFocusSoon() } }
        }

        func addPlaceholder(_ text: String) {
            placeholder.text = text
            placeholder.textColor = .placeholderText
            placeholder.isAccessibilityElement = false
            placeholder.adjustsFontSizeToFitWidth = true
            placeholder.minimumScaleFactor = 0.6
            addSubview(placeholder)
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidShow), name: UIResponder.keyboardDidShowNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidHide), name: UIResponder.keyboardDidHideNotification, object: nil)
        }

        /// The middle of the field. The system's own point follows the text and is missing without any.
        override var accessibilityActivationPoint: CGPoint {
            get {
                let frame = UIAccessibility.convertToScreenCoordinates(bounds, in: self)
                return CGPoint(x: frame.midX, y: frame.midY)
            }
            set {}
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            appeared = window == nil ? nil : .now
            keyboardShown = nil
            followFocusSoon()
            if let appeared { for delay in [1.0, 2, 4, 8] { insist(after: delay, since: appeared) } }
        }

        /// The system may also agree and still show no keyboard, if the app was not quite in front yet.
        /// Then the field has to ask once more. Never after something was written.
        private func insist(after delay: TimeInterval, since start: ContinuousClock.Instant) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, appeared == start, wantsFocus, keyboardShown == nil, !Self.isKeyboardUp, text.isEmpty else { return }
                // Not in the middle of leaving the app.
                guard window?.windowScene?.activationState == .foregroundActive else { return }
                if isFirstResponder { _ = resignFirstResponder() }
                followFocus()
            }
        }

        private var appeared: ContinuousClock.Instant?
        private var keyboardShown: ContinuousClock.Instant?

        private static var isKeyboardUp = false

        @objc func keyboardDidHide() { Self.isKeyboardUp = false }

        @objc func keyboardDidShow() {
            Self.isKeyboardUp = true
            if isFirstResponder, keyboardShown == nil { keyboardShown = .now }
        }

        /// While the app and the sheet are still opening, the system may refuse the keyboard or take it away.
        /// Neither is the user's wish. Over once the keyboard stands. Right after the device was started
        /// that can take many seconds.
        var isSettling: Bool {
            guard let appeared else { return false }
            if let keyboardShown { return ContinuousClock.now - keyboardShown < .milliseconds(500) }
            return ContinuousClock.now - appeared < .seconds(20)
        }

        func followFocusSoon() {
            DispatchQueue.main.async { [weak self] in self?.followFocus() }
        }

        private func followFocus() {
            guard window != nil, wantsFocus != isFirstResponder else { return }
            guard wantsFocus else { return _ = resignFirstResponder() }
            guard !becomeFirstResponder(), isSettling else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.followFocus() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            placeholder.frame = CGRect(x: 0, y: 0, width: bounds.width, height: font?.lineHeight ?? 24)
            // It scrolled for a new line before it had grown. Never measure here: that asks for the next layout.
            if contentOffset.y != 0, contentSize.height <= bounds.height + 1 { contentOffset = .zero }
        }

        func show(_ text: String, marks: [NSRange], font: UIFont) {
            // While a character is being composed or dictated, the text belongs to the keyboard.
            guard markedTextRange == nil else { return placeholder.isHidden = true }
            let isOther = self.text != text, isResized = self.font != font
            if isOther {
                self.text = text
                selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
            placeholder.isHidden = !text.isEmpty
            guard isOther || isResized || marks != self.marks || typingAttributes[.underlineStyle] != nil else { return }
            self.marks = marks
            let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
            placeholder.font = font
            if text.isEmpty { self.font = font }
            let selection = selectedRange
            textStorage.beginEditing()
            textStorage.setAttributes(plain, range: NSRange(location: 0, length: textStorage.length))
            for mark in marks where NSMaxRange(mark) <= textStorage.length {
                textStorage.addAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: UIColor(Color.todoRim)], range: mark)
            }
            textStorage.endEditing()
            if selectedRange != selection { selectedRange = selection }
            // What follows is written without the line.
            typingAttributes = plain
        }
    }
}
