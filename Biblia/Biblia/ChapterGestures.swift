import SwiftUI

/// A marker inside the chapter content attaches to its enclosing scroll view.
struct ChapterGestures: UIViewRepresentable {
    let playing: Bool
    let turn: (Int) -> Void

    let advance: () -> Void

    func makeUIView(context: Context) -> Marker { Marker() }
    func updateUIView(_ view: Marker, context: Context) {
        view.turn = turn
        view.advance = advance
        view.playing = playing
        view.syncPlayback()
    }

    static func dismantleUIView(_ view: Marker, coordinator: ()) { view.detach() }

    final class Marker: UIView, UIGestureRecognizerDelegate {
        var turn: ((Int) -> Void)?
        var advance: (() -> Void)?
        var playing = false
        private var displayLink: CADisplayLink?
        private var atEndFor: TimeInterval = 0

        func syncPlayback() {
            guard playing, window != nil, scroll != nil else {
                displayLink?.invalidate()
                displayLink = nil
                atEndFor = 0
                return
            }
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFramesPerSecond = 30
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let scroll, scroll.bounds.height > 0, scroll.contentSize.height > 0,
                  !scroll.isTracking, !scroll.isDragging, !scroll.isDecelerating else {
                atEndFor = 0
                return
            }
            let dt = min(link.targetTimestamp - link.timestamp, 0.1)
            let bottom = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
            if scroll.contentOffset.y < bottom {
                atEndFor = 0
                scroll.contentOffset.y = min(bottom, scroll.contentOffset.y + 24 * dt)
            } else {
                atEndFor += dt
                if atEndFor >= 4 {
                    atEndFor = 0
                    advance?()
                }
            }
        }

        private weak var scroll: UIScrollView?
        private lazy var drag: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(track(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            pan.delegate = self
            return pan
        }()
        private var edgeTurn = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { detach(); return }
            var parent = superview
            while let view = parent {
                if let host = view as? UIScrollView {
                    if host !== scroll {
                        detach()
                        scroll = host
                        host.addGestureRecognizer(drag)
                        syncPlayback()
                    }
                    return
                }
                parent = view.superview
            }
        }

        func detach() {
            scroll?.removeGestureRecognizer(drag)
            scroll = nil
            syncPlayback()
            edgeTurn = 0
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func track(_ pan: UIPanGestureRecognizer) {
            guard let scroll else { return }
            let delta = pan.translation(in: scroll)
            let y = scroll.contentOffset.y
            let top = -scroll.adjustedContentInset.top
            let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            switch pan.state {
            case .began:
                edgeTurn = 0
            case .changed:
                if abs(delta.y) > abs(delta.x) * 1.5 {
                    if delta.y > 0 && top - y > 48 { edgeTurn = -1 }
                    else if delta.y < 0 && y - bottom > 48 { edgeTurn = 1 }
                    else if y >= top - 20 && y <= bottom + 20 { edgeTurn = 0 }
                } else { edgeTurn = 0 }
            case .ended:
                if abs(delta.x) >= 65 && abs(delta.x) > abs(delta.y) * 1.6 {
                    turn?(delta.x < 0 ? 1 : -1)
                } else if edgeTurn != 0 && abs(delta.y) > abs(delta.x) * 1.5 {
                    turn?(edgeTurn)
                }
                edgeTurn = 0
            default:
                edgeTurn = 0
            }
        }
    }
}
