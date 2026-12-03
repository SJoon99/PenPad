import Foundation

final class PencilTapDrag {
    private struct Contact {
        let start: CGPoint
        let time: TimeInterval
        let holdsButton: Bool
        var last: CGPoint
        var remainder = CGPoint.zero
        var moved = false
        var drifted = false
    }

    private let send: (InputEvent) -> Void
    private var contact: Contact?
    private var firstTap: (position: CGPoint, time: TimeInterval)?

    init(send: @escaping (InputEvent) -> Void) {
        self.send = send
    }

    func begin(at point: CGPoint, time: TimeInterval) {
        if contact != nil {
            cancel()
        }
        let match = firstTap.map {
            time >= $0.time && time <= $0.time + 0.4 && distanceSquared(point, $0.position) <= 36 * 36
        } ?? false
        firstTap = nil
        contact = Contact(start: point, time: time, holdsButton: match, last: point)
        if match {
            send(.leftButton(true))
        }
    }

    func move(to point: CGPoint) {
        guard var current = contact else { return }
        let distance = distanceSquared(point, current.start)
        current.drifted = current.drifted || distance > 8 * 8
        if !current.moved {
            guard distance > 6 * 6 else { return }
            current.moved = true
            // Begin relative motion at the edge of the dead zone.
            let fraction = 6 / distance.squareRoot()
            current.last = CGPoint(
                x: current.start.x + (point.x - current.start.x) * fraction,
                y: current.start.y + (point.y - current.start.y) * fraction
            )
        }
        let deltaX = (point.x - current.last.x) * 2 + current.remainder.x
        let deltaY = (point.y - current.last.y) * 2 + current.remainder.y
        let dx = wheelOrPointerDelta(deltaX)
        let dy = wheelOrPointerDelta(deltaY)
        current.last = point
        current.remainder = CGPoint(x: deltaX - CGFloat(dx), y: deltaY - CGFloat(dy))
        contact = current
        if dx != 0 || dy != 0 {
            send(.move(dx: dx, dy: dy))
        }
    }

    func end(at point: CGPoint, time: TimeInterval) {
        move(to: point)
        guard let current = contact else { return }
        contact = nil
        if current.holdsButton {
            send(.leftButton(false))
        } else if !current.drifted && time >= current.time && time <= current.time + 0.25 {
            firstTap = (point, time)
        }
    }

    func cancel() {
        let held = contact?.holdsButton == true
        contact = nil
        cancelPendingTap()
        if held {
            send(.leftButton(false))
        }
    }

    func cancelPendingTap() {
        firstTap = nil
    }

    private func distanceSquared(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
        let dx = first.x - second.x
        let dy = first.y - second.y
        return dx * dx + dy * dy
    }
}

struct FingerScrollGesture {
    private let origin: CGPoint
    private var previousY: CGFloat = 0
    private var remainder: CGFloat = 0
    private var phase = Phase.deciding

    private enum Phase {
        case deciding, vertical, rejected
    }

    init(origin: CGPoint) {
        self.origin = origin
    }

    mutating func move(to point: CGPoint) -> Int16 {
        switch phase {
        case .rejected:
            return 0
        case .deciding:
            let horizontal = abs(point.x - origin.x)
            let vertical = abs(point.y - origin.y)
            guard max(horizontal, vertical) >= 8 else { return 0 }
            guard vertical >= horizontal else {
                phase = .rejected
                return 0
            }
            phase = .vertical
            previousY = origin.y + (point.y >= origin.y ? 8 : -8)
        case .vertical:
            break
        }

        let units = (point.y - previousY) * 3 + remainder
        let delta = wheelOrPointerDelta(units)
        previousY = point.y
        remainder = units - CGFloat(delta)
        return delta
    }
}

enum PadMapping {
    static func area(in bounds: CGRect, monitor: MonitorSize) -> CGRect {
        guard monitor.width > 0 && monitor.height > 0 else { return .zero }
        let available = bounds.insetBy(dx: 10, dy: 10)
        guard !available.isEmpty else { return .zero }
        let aspect = CGFloat(monitor.width) / CGFloat(monitor.height)
        let width = min(available.width, available.height * aspect)
        let height = width / aspect
        return CGRect(x: available.midX - width / 2, y: available.midY - height / 2, width: width, height: height)
    }

    static func coordinates(_ point: CGPoint, in area: CGRect) -> (x: UInt16, y: UInt16) {
        guard !area.isEmpty else { return (0, 0) }
        return (
            normalize((point.x - area.minX) / area.width, maximum: .max),
            normalize((point.y - area.minY) / area.height, maximum: .max)
        )
    }

    static func pressure(_ force: CGFloat, maximum: CGFloat) -> UInt16 {
        guard maximum.isFinite && maximum > 0 else { return 512 }
        return max(1, normalize(force / maximum, maximum: 1024))
    }

    private static func normalize(_ value: CGFloat, maximum: UInt16) -> UInt16 {
        guard value.isFinite else { return 0 }
        return UInt16((max(0, min(1, value)) * CGFloat(maximum)).rounded())
    }
}

private func wheelOrPointerDelta(_ value: CGFloat) -> Int16 {
    guard value.isFinite else { return 0 }
    return Int16(max(CGFloat(Int16.min), min(CGFloat(Int16.max), value)))
}
