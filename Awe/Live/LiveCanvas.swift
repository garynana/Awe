// SPDX-License-Identifier: GPL-3.0-only
import AVFoundation
import SwiftUI

/// 播放层和缩放容器都留在原处。翻间、弹幕和单指横滑按落指位置分流。
struct LiveCanvas: UIViewRepresentable {
    let layer: CALayer
    let media: CGRect
    let chat: CGRect
    let enabled: Bool
    let ready: Bool
    let spread: () -> Void
    let restore: () -> Void
    let clear: () -> Void
    let exitProgress: (CGFloat) -> Void
    let exit: () -> Void
    let startPiP: () -> Void

    func makeUIView(context: Context) -> Host { Host(self) }
    func updateUIView(_ view: Host, context: Context) { view.update(self) }
    static func dismantleUIView(_ view: Host, coordinator: ()) { view.detach() }

    final class Host: UIView, UIGestureRecognizerDelegate {
        private let surface = UIView()
        private let zoomer = UIView()
        private lazy var zoom = MediaZoom(in: surface, target: zoomer)
        private let pan = UIPanGestureRecognizer()
        private var canvas: LiveCanvas
        private enum Action { case chat, exit, horizontal, vertical }
        private var action = Action.horizontal
        private var origin = CGPoint.zero

        init(_ canvas: LiveCanvas) {
            self.canvas = canvas
            super.init(frame: .zero)
            addSubview(surface)
            surface.addSubview(zoomer)
            (canvas.layer as? AVSampleBufferDisplayLayer)?.videoGravity = .resizeAspectFill
            zoomer.layer.addSublayer(canvas.layer)
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.addTarget(self, action: #selector(moved))
        }
        required init?(coder: NSCoder) { fatalError() }

        func update(_ next: LiveCanvas) {
            if canvas.ready && !next.ready { zoom.unzoom() }
            if next.media != canvas.media { setNeedsLayout() }
            canvas = next
            zoom.canZoom = next.enabled
            zoom.isClean = next.ready
            zoom.onSpread = next.spread
            zoom.onExitClean = next.restore
            pan.isEnabled = next.enabled
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            surface.frame = bounds
            zoomer.bounds = bounds
            zoomer.center = CGPoint(x: bounds.midX, y: bounds.midY)
            zoom.mediaFrame = canvas.media
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            canvas.layer.frame = canvas.media
            CATransaction.commit()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let pager = view as? UIScrollView {
                    pager.addGestureRecognizer(pan)
                    // 先判断是不是在翻弹幕。即使内层列表没有足够的内容滚动，也不能翻间。
                    pager.panGestureRecognizer.require(toFail: pan)
                    return
                }
                ancestor = view.superview
            }
        }

        func detach() { pan.view?.removeGestureRecognizer(pan) }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            origin = touch.location(in: self)
            return bounds.contains(origin)
        }

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard gesture === pan else { return super.gestureRecognizerShouldBegin(gesture) }
            let v = pan.velocity(in: self)
            let horizontal = abs(v.x) > abs(v.y) * 1.25
            if origin.x < 24, horizontal, v.x > 0 {
                action = .exit
            } else if canvas.chat.contains(origin) {
                action = .chat
            } else if zoom.isZoomed {
                return false
            } else if horizontal {
                action = .horizontal
            } else if canvas.ready {
                action = .vertical
            } else { return false }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard action == .chat, let pager = pan.view, let view = other.view else { return false }
            return view !== pager && view.isDescendant(of: pager)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // iOS 26 的整页返回不能抢走中间右滑。
            guard let view = other.view, let pager = pan.view else { return false }
            return view !== pager && pager.isDescendant(of: view) && other is UIPanGestureRecognizer
        }

        @objc private func moved() {
            let delta = pan.translation(in: pan.view)
            if action == .exit, pan.state == .changed {
                canvas.exitProgress(max(0, delta.x))
            }
            if action == .exit, pan.state == .cancelled { canvas.exitProgress(0) }
            guard pan.state == .ended else { return }
            switch action {
            case .exit:
                if delta.x > bounds.width * 0.24 || (delta.x > 32 && pan.velocity(in: self).x > 550) {
                    canvas.exit()
                } else { canvas.exitProgress(0) }
            case .horizontal:
                if delta.x > 52 { canvas.clear() }
                if delta.x < -48 { canvas.restore() }
            case .vertical:
                if delta.y < -60 { canvas.startPiP() }
            case .chat: break
            }
        }
    }
}
