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
    let dragState: TimelineDragState
    let allowsSwipes: Bool

    func makeUIView(context: Context) -> Marker { Marker(dragState: dragState) }
    func updateUIView(_ marker: Marker, context: Context) {
        marker.allowsSwipes = allowsSwipes
        marker.disableClipping()
    }

    final class Marker: UIView {
        private let dragState: TimelineDragState
        private let observedGestures = NSHashTable<UIGestureRecognizer>.weakObjects()
        private weak var list: UIScrollView?
        private var isRowMasked = false
        private var displayLink: CADisplayLink?
        private var restingFrames = 0

        /// Finishing the plan removes the swipe actions, but the system leaves an open row open.
        var allowsSwipes = true {
            didSet {
                guard oldValue, !allowsSwipes, isSwipedOpen else { return }
                DispatchQueue.main.async { [weak self] in self?.closeSwipe() }
            }
        }

        private func closeSwipe() {
            guard let list = list as? UICollectionView else { return }
            // Entering edit mode is the public way to close it; leaving again keeps everything else as is.
            list.isEditing = true
            list.isEditing = false
        }

        init(dragState: TimelineDragState) {
            self.dragState = dragState
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            guard newWindow == nil else { return }
            observedGestures.allObjects.forEach { $0.removeTarget(self, action: #selector(listDidReceiveGesture)) }
            observedGestures.removeAllObjects()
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

        @objc private func listDidReceiveGesture() {
            disableClipping()
            // The system may set the mask after notifying us.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                disableClipping()
                // Moving a row starts shortly after its gesture, so watch for a moment in any case.
                if !(list?.isDragging ?? false) { startFollowing() }
            }
        }

        // MARK: Following a row

        /// Deleting and closing a row replace its mask without any gesture. So as long as it
        /// is swiped open, it is checked with every frame.
        private func startFollowing() {
            restingFrames = 0
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(follow))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func follow() {
            disableClipping()
            let isReordering = (list as? UICollectionView)?.hasActiveDrag ?? false
            // The lifted copy of a row is outside the list and knows nothing about the drag.
            if list != nil { dragState.report(isReordering) }
            let isActive = isReordering || isRowMasked || isSwipedOpen
            restingFrames = isActive ? 0 : restingFrames + 1
            if restingFrames > 60 { stopFollowing() }
        }

        private var isSwipedOpen: Bool {
            guard let list else { return false }
            return abs(convert(bounds, to: list).minX) > 0.5
        }

        private func stopFollowing() {
            displayLink?.invalidate()
            displayLink = nil
        }

        // MARK: Clipping

        private func observeGestures(of list: UIScrollView) {
            for gesture in list.gestureRecognizers ?? [] where !observedGestures.contains(gesture) {
                gesture.addTarget(self, action: #selector(listDidReceiveGesture))
                observedGestures.add(gesture)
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
            self.list = list
            if let list {
                observeGestures(of: list)
                hideClosingLine(of: list)
            }
        }

        // MARK: Closing line

        /// While the list makes room for a new block, it shows the hairline below its last row,
        /// even though all separators are hidden. The line is always there, directly in the list.
        /// The system resets its visibility on every layout, but leaves a mask alone.
        private func hideClosingLine(of list: UIScrollView) {
            for view in list.subviews where view.mask == nil && !(view is UICollectionViewCell) {
                guard view.bounds.height <= 1, view.bounds.width > list.bounds.width / 2 else { continue }
                view.mask = UIView()
            }
        }
    }

    private final class MaskExtension: UIView {}
}
