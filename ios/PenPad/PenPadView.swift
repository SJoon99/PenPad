import UIKit

final class PenPadView: UIView {
    private let mode: PenPadMode
    private let monitor: MonitorSize
    private let send: (InputEvent) -> Void
    private let pencilGesture: PencilTapDrag
    private let tabletOutline = CALayer()

    private var previousBounds = CGRect.zero
    private var tabletArea = CGRect.zero
    private var pencilTouch: UITouch?
    private var fingers = Set<UITouch>()
    private var scroll: FingerScrollGesture?
    private var lastTabletPosition: (x: UInt16, y: UInt16)?

    init(mode: PenPadMode, monitor: MonitorSize, send: @escaping (InputEvent) -> Void) {
        self.mode = mode
        self.monitor = monitor
        self.send = send
        pencilGesture = PencilTapDrag(send: send)
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityLabel = mode == .touchpad ? "Apple Pencil 터치패드" : "Apple Pencil 입력판"
        backgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.11, alpha: 1)

        if mode == .tablet {
            tabletOutline.backgroundColor = UIColor(red: 0.09, green: 0.12, blue: 0.17, alpha: 1).cgColor
            tabletOutline.borderColor = UIColor(red: 0.24, green: 0.29, blue: 0.38, alpha: 1).cgColor
            tabletOutline.borderWidth = 1
            layer.addSublayer(tabletOutline)

            let hover = UIHoverGestureRecognizer(target: self, action: #selector(trackPencilHover(_:)))
            hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            hover.cancelsTouchesInView = false
            hover.delaysTouchesBegan = false
            addGestureRecognizer(hover)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(mode:monitor:send:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds != previousBounds else { return }
        releaseInput()
        previousBounds = bounds
        if mode == .tablet {
            tabletArea = PadMapping.area(in: bounds, monitor: monitor)
            tabletOutline.frame = tabletArea
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            releaseInput()
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if mode == .touchpad {
            fingers.formUnion(touches.filter { $0.type == .direct })
        }
        if pencilTouch == nil, let pencil = touches.first(where: { $0.type == .pencil }) {
            beginPencil(pencil)
        }
        restartFingerScroll()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let pencil = pencilTouch {
            guard touches.contains(pencil) else { return }
            for sample in event?.coalescedTouches(for: pencil) ?? [pencil] {
                if mode == .touchpad {
                    pencilGesture.move(to: sample.preciseLocation(in: self))
                } else {
                    sendTablet(.drag, at: sample.preciseLocation(in: self), pressure: pressure(of: sample))
                }
            }
        } else if !fingers.isDisjoint(with: touches) {
            updateFingerScroll()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let pencil = pencilTouch, touches.contains(pencil) {
            endPencil(pencil)
        } else if pencilTouch == nil && fingers.count == 1 && !fingers.isDisjoint(with: touches) {
            updateFingerScroll()
        }
        fingers.subtract(touches)
        restartFingerScroll()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let pencil = pencilTouch, touches.contains(pencil) {
            releaseInput()
        } else {
            fingers.subtract(touches)
            restartFingerScroll()
        }
    }

    func releaseInput() {
        if mode == .touchpad {
            pencilGesture.cancel()
        } else {
            if pencilTouch != nil, let last = lastTabletPosition {
                send(.pen(.up, x: last.x, y: last.y, pressure: 0))
            }
            leaveTablet()
        }
        pencilTouch = nil
        fingers.removeAll()
        scroll = nil
    }

    private func beginPencil(_ touch: UITouch) {
        let point = touch.preciseLocation(in: self)
        if mode == .touchpad {
            pencilTouch = touch
            pencilGesture.begin(at: point, time: touch.timestamp)
        } else if tabletArea.contains(point) {
            pencilTouch = touch
            sendTablet(.down, at: point, pressure: pressure(of: touch))
        }
    }

    private func endPencil(_ touch: UITouch) {
        let point = touch.preciseLocation(in: self)
        pencilTouch = nil
        if mode == .touchpad {
            pencilGesture.end(at: point, time: touch.timestamp)
        } else {
            sendTablet(.up, at: point, pressure: 0)
            leaveTablet()
        }
    }

    private func restartFingerScroll() {
        scroll = fingerCenter().map(FingerScrollGesture.init(origin:))
    }

    private func updateFingerScroll() {
        guard let center = fingerCenter() else {
            scroll = nil
            return
        }
        guard let delta = scroll?.move(to: center) else {
            scroll = FingerScrollGesture(origin: center)
            return
        }
        if delta != 0 {
            pencilGesture.cancelPendingTap()
            send(.scroll(delta))
        }
    }

    private func fingerCenter() -> CGPoint? {
        guard mode == .touchpad && pencilTouch == nil && (1...2).contains(fingers.count) else { return nil }
        var center = CGPoint.zero
        for finger in fingers {
            guard finger.majorRadius < 24 else { return nil }
            let point = finger.location(in: self)
            center.x += point.x
            center.y += point.y
        }
        return CGPoint(x: center.x / CGFloat(fingers.count), y: center.y / CGFloat(fingers.count))
    }

    @objc private func trackPencilHover(_ recognizer: UIHoverGestureRecognizer) {
        guard pencilTouch == nil else { return }
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began, .changed:
            if tabletArea.contains(point) {
                sendTablet(.hover, at: point, pressure: 0)
            } else {
                leaveTablet()
            }
        case .ended, .cancelled, .failed:
            leaveTablet()
        default:
            break
        }
    }

    private func sendTablet(_ phase: PenPhase, at point: CGPoint, pressure: UInt16) {
        guard !tabletArea.isEmpty else { return }
        let position = PadMapping.coordinates(point, in: tabletArea)
        lastTabletPosition = position
        send(.pen(phase, x: position.x, y: position.y, pressure: pressure))
    }

    private func leaveTablet() {
        guard let last = lastTabletPosition else { return }
        lastTabletPosition = nil
        send(.pen(.leave, x: last.x, y: last.y, pressure: 0))
    }

    private func pressure(of touch: UITouch) -> UInt16 {
        PadMapping.pressure(touch.force, maximum: touch.maximumPossibleForce)
    }
}
