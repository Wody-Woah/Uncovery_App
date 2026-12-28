#if DEBUG
import UIKit

/// Showcase recordings: a soft circle wherever the screen is touched, so viewers can follow along.
/// Debug builds only, and only when launched with -showTouches.
enum TouchIndicator {
    static func installIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-showTouches") else { return }
        Task { @MainActor in
            for _ in 0..<40 {
                let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
                if let window = windows.first(where: \.isKeyWindow) ?? windows.first {
                    window.addGestureRecognizer(TouchDotRecognizer())
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}

private final class TouchDotRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let view else { return }
        for touch in touches { dot(at: touch.location(in: view), in: view) }
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    private func dot(at point: CGPoint, in view: UIView) {
        let size: CGFloat = 46
        let dot = UIView(frame: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
        dot.isUserInteractionEnabled = false
        dot.layer.cornerRadius = size / 2
        dot.backgroundColor = UIColor.white.withAlphaComponent(0.35)
        dot.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
        dot.layer.borderWidth = 2
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.25
        dot.layer.shadowRadius = 4
        view.addSubview(dot)
        UIView.animate(withDuration: 0.6, delay: 0.25, options: .curveEaseOut) {
            dot.alpha = 0
            dot.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
        } completion: { _ in dot.removeFromSuperview() }
    }
}
#endif
