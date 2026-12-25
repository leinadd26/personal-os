import SwiftUI
import UIKit

/// Lets swiped rows glide past the list's edges.
///
/// `scrollClipDisabled()` has no effect on `List`, so this marker sits in a row's background
/// and switches clipping off on the way up to the list. While a row is being swiped, the system
/// also masks that row to its original frame. The marker therefore observes the list's own pan
/// gestures and widens the mask. The mask itself must stay: the system aborts the swipe action
/// with an exception if it is gone. This changes nothing about how they work, and if a
/// future system arranges its views differently, rows are merely cut off again.
struct ListClipDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> Marker { Marker() }
    func updateUIView(_ marker: Marker, context: Context) { marker.disableClipping() }

    final class Marker: UIView {
        private let observedPans = NSHashTable<UIPanGestureRecognizer>.weakObjects()
        private var isRowMasked = false
        private var displayLink: CADisplayLink?
        private var unmaskedFrames = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            guard newWindow == nil else { return }
            observedPans.allObjects.forEach { $0.removeTarget(self, action: #selector(listDidPan)) }
            observedPans.removeAllObjects()
            stopFollowing()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            disableClipping()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            disableClipping()
        }

        @objc private func listDidPan() {
            disableClipping()
            // The system may set the mask after notifying us.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                disableClipping()
                if isRowMasked { startFollowing() }
            }
        }

        // MARK: Following a swiped row

        /// Deleting replaces the mask without any gesture. So as long as a row is masked,
        /// it is checked with every frame.
        private func startFollowing() {
            unmaskedFrames = 0
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(follow))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func follow() {
            disableClipping()
            unmaskedFrames = isRowMasked ? 0 : unmaskedFrames + 1
            if unmaskedFrames > 10 { stopFollowing() }
        }

        private func stopFollowing() {
            displayLink?.invalidate()
            displayLink = nil
        }

        // MARK: Clipping

        private func observePans(of list: UIScrollView) {
            for case let pan as UIPanGestureRecognizer in list.gestureRecognizers ?? []
            where !observedPans.contains(pan) {
                pan.addTarget(self, action: #selector(listDidPan))
                observedPans.add(pan)
            }
        }

        /// The system keeps resetting the mask's frame, for example when its spring takes over
        /// after letting go. A wide, opaque subview extends the visible area regardless of that.
        private func widen(_ mask: UIView) {
            mask.clipsToBounds = false
            guard !mask.subviews.contains(where: { $0 is MaskExtension }) else { return }
            let overflow = Metrics.swipeOverflow
            let extensionView = MaskExtension(frame: mask.bounds.insetBy(dx: -overflow, dy: 0))
            extensionView.backgroundColor = .black
            extensionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            mask.addSubview(extensionView)
        }

        func disableClipping() {
            guard window != nil else { return }
            isRowMasked = false
            var list: UIScrollView?
            var current = superview
            while let view = current, !(view is UIWindow) {
                // Beyond the list, only wrappers of the same width belong to it.
                if let list, view.bounds.width > list.bounds.width + 1 { break }
                view.clipsToBounds = false
                if list == nil, let mask = view.mask {
                    isRowMasked = true
                    widen(mask)
                }
                list = list ?? view as? UIScrollView
                current = view.superview
            }
            if let list { observePans(of: list) }
        }
    }

    private final class MaskExtension: UIView {}
}
