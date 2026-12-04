import AppKit
import CoreGraphics

struct MacDisplay {
    let id: CGDirectDisplayID
    let name: String
    fileprivate let bounds: CGRect

    var width: Int { Int(bounds.width) }
    var height: Int { Int(bounds.height) }

    static func available() -> [MacDisplay] {
        NSScreen.screens.enumerated().compactMap { index, screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let id = CGDirectDisplayID(number.uint32Value)
            // Quartz cursor positions use the global, top-left-based display coordinates.
            let bounds = CGDisplayBounds(id)
            guard bounds.width >= 1, bounds.height >= 1 else { return nil }
            let name = screen.localizedName.isEmpty ? "디스플레이 \(index + 1)" : screen.localizedName
            return MacDisplay(id: id, name: name, bounds: bounds)
        }
    }
}

/// All calls, including reset, run on the receiver's main queue.
final class MacInput {
    private struct Contact {
        let location: CGPoint
        let startedAt: TimeInterval
        let eventNumber: Int64
        let clickCount: Int64
        let isPen: Bool
        var dragged = false
    }

    private let display: MacDisplay
    private let displayBounds: [CGRect]
    private let source = CGEventSource(stateID: .hidSystemState)
    private let tabletID = Int64(UInt16.random(in: 0x4000...0x7fff))
    private var contact: Contact?
    private var previousClick: Contact?
    private var eventNumber: Int64 = 0
    private var penPosition: CGPoint?
    private var scrollRemainder = 0

    init(display: MacDisplay) {
        self.display = display
        let bounds = MacDisplay.available().map(\.bounds)
        self.displayBounds = bounds.isEmpty ? [display.bounds] : bounds
    }

    static func isTrusted(prompt: Bool) -> Bool {
        if CGPreflightPostEventAccess() {
            return true
        }
        return prompt && CGRequestPostEventAccess()
    }

    func move(dx: Int, dy: Int) {
        guard dx != 0 || dy != 0, let cursor = cursorPosition() else { return }
        let next = CGPoint(x: cursor.x + CGFloat(dx), y: cursor.y + CGFloat(dy))
        let destination = clampToDesktop(next)
        if let contact, !contact.isPen {
            drag(to: destination, from: cursor)
        } else {
            postMouse(.mouseMoved, at: destination, from: cursor)
        }
    }

    func button(pressed: Bool) {
        if pressed {
            guard contact == nil, let cursor = cursorPosition() else { return }
            beginContact(at: cursor)
        } else if let contact, !contact.isPen {
            endContact(at: cursorPosition() ?? contact.location)
        }
    }

    func click() {
        guard contact == nil, let cursor = cursorPosition() else { return }
        beginContact(at: cursor)
        endContact(at: cursor)
    }

    func scroll(units: Int) {
        // The wire uses 120 units per detent. Pixel events retain partial detents.
        let scaled = scrollRemainder + units * 48
        let pixels = scaled / 120
        scrollRemainder = scaled % 120
        guard pixels != 0 else { return }
        CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
            wheel1: Int32(pixels), wheel2: 0, wheel3: 0
        )?.post(tap: .cghidEventTap)
    }

    func pen(kind: UInt8, x: UInt16, y: UInt16, pressure: UInt16) {
        let point = map(x: x, y: y)
        let force = Double(min(pressure, 1024)) / 1024
        switch kind {
        case 1: // Hover
            if let lastPoint = penPosition, contact?.isPen == true {
                endContact(at: lastPoint)
            }
            enterProximity(at: point)
            postMouse(.mouseMoved, at: point, from: penPosition, pressure: 0)
            penPosition = point
        case 2: // Down
            guard contact == nil else { return }
            enterProximity(at: point)
            beginContact(at: point, pressure: force)
            penPosition = point
        case 3: // Drag
            guard let lastPoint = penPosition, contact?.isPen == true else { return }
            drag(to: point, from: lastPoint, pressure: force)
            penPosition = point
        case 4: // Up
            guard contact?.isPen == true else { return }
            endContact(at: point)
            penPosition = point
        case 5: // Leave
            leaveProximity()
        default:
            break
        }
    }

    func reset() {
        button(pressed: false)
        leaveProximity()
        previousClick = nil
        scrollRemainder = 0
    }

    private func beginContact(at point: CGPoint, pressure: Double? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        let isPen = pressure != nil
        let clickCount: Int64
        if let previousClick, previousClick.isPen == isPen,
           now - previousClick.startedAt <= NSEvent.doubleClickInterval,
           isNear(previousClick.location, point) {
            clickCount = min(previousClick.clickCount + 1, 3)
        } else {
            clickCount = 1
        }
        eventNumber += 1
        let next = Contact(
            location: point, startedAt: now, eventNumber: eventNumber, clickCount: clickCount, isPen: isPen
        )
        contact = next
        postMouse(.leftMouseDown, at: point, pressure: pressure, contact: next)
    }

    private func drag(to point: CGPoint, from previous: CGPoint, pressure: Double? = nil) {
        guard var active = contact else { return }
        active.dragged = active.dragged || !isNear(active.location, point)
        contact = active
        postMouse(.leftMouseDragged, at: point, from: previous, pressure: pressure, contact: active)
    }

    private func endContact(at point: CGPoint) {
        guard let active = contact else { return }
        postMouse(.leftMouseUp, at: point, pressure: active.isPen ? 0 : nil, contact: active)
        contact = nil
        previousClick = !active.dragged && isNear(active.location, point) ? active : nil
    }

    private func enterProximity(at point: CGPoint) {
        guard penPosition == nil else { return }
        postProximity(at: point, entered: true)
        penPosition = point
    }

    private func leaveProximity() {
        guard let point = penPosition else { return }
        if contact?.isPen == true {
            endContact(at: point)
        }
        postProximity(at: point, entered: false)
        penPosition = nil
        previousClick = nil
    }

    private func postProximity(at point: CGPoint, entered: Bool) {
        guard let event = CGEvent(source: source) else { return }
        event.type = .tabletProximity
        event.location = point
        event.setIntegerValueField(.tabletProximityEventDeviceID, value: tabletID)
        event.setIntegerValueField(.tabletProximityEventPointerID, value: tabletID)
        event.setIntegerValueField(.tabletProximityEventPointerType, value: Int64(NSEvent.PointingDeviceType.pen.rawValue))
        event.setIntegerValueField(.tabletProximityEventEnterProximity, value: entered ? 1 : 0)
        event.post(tap: .cghidEventTap)
    }

    private func postMouse(
        _ type: CGEventType, at point: CGPoint, from previous: CGPoint? = nil,
        pressure: Double? = nil, contact: Contact? = nil
    ) {
        guard let event = CGEvent(
            mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left
        ) else { return }
        if let pressure {
            // Quartz accepts tablet data on a mouse event after setting the tablet subtype.
            event.setIntegerValueField(.mouseEventSubtype, value: Int64(CGEventMouseSubtype.tabletPoint.rawValue))
            event.setIntegerValueField(.tabletEventDeviceID, value: tabletID)
            let bounds = display.bounds
            let horizontal = tabletCoordinate(point.x - bounds.minX, in: bounds.width)
            let vertical = tabletCoordinate(point.y - bounds.minY, in: bounds.height)
            event.setIntegerValueField(.tabletEventPointX, value: horizontal)
            event.setIntegerValueField(.tabletEventPointY, value: vertical)
            let isDown = type == .leftMouseDown || type == .leftMouseDragged
            event.setIntegerValueField(.tabletEventPointButtons, value: isDown ? 1 : 0)
            event.setDoubleValueField(.tabletEventPointPressure, value: pressure)
            event.setDoubleValueField(.mouseEventPressure, value: pressure)
        }
        if let previous {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64((point.x - previous.x).rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64((point.y - previous.y).rounded()))
        }
        if let contact {
            event.setIntegerValueField(.mouseEventNumber, value: contact.eventNumber)
            event.setIntegerValueField(.mouseEventClickState, value: contact.clickCount)
        }
        event.post(tap: .cghidEventTap)
    }

    private func cursorPosition() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    private func map(x: UInt16, y: UInt16) -> CGPoint {
        let bounds = display.bounds
        let maximum = CGFloat(UInt16.max)
        return CGPoint(
            x: bounds.minX + CGFloat(x) * (bounds.width - 1) / maximum,
            y: bounds.minY + CGFloat(y) * (bounds.height - 1) / maximum
        )
    }

    private func tabletCoordinate(_ offset: CGFloat, in extent: CGFloat) -> Int64 {
        Int64((offset * CGFloat(UInt16.max) / max(extent - 1, 1)).rounded())
    }

    private func clampToDesktop(_ point: CGPoint) -> CGPoint {
        if displayBounds.contains(where: { $0.contains(point) }) { return point }
        var nearest = point
        var shortest = CGFloat.infinity
        for bounds in displayBounds {
            let clamped = CGPoint(
                x: min(max(point.x, bounds.minX), bounds.maxX - 1),
                y: min(max(point.y, bounds.minY), bounds.maxY - 1)
            )
            let dx = clamped.x - point.x
            let dy = clamped.y - point.y
            let distance = dx * dx + dy * dy
            if distance < shortest {
                shortest = distance
                nearest = clamped
            }
        }
        return nearest
    }

    private func isNear(_ first: CGPoint, _ second: CGPoint) -> Bool {
        abs(first.x - second.x) <= 4 && abs(first.y - second.y) <= 4
    }
}
