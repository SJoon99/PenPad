import Foundation

enum PenPadMode: Int, Sendable {
    case touchpad
    case tablet
}

struct PairingCode: Sendable {
    let address: String
    let port: UInt16
    let certificatePin: Data
    let token: Data

    init(parsing text: String) throws {
        guard text.utf8.count <= 160 else {
            throw PenPadProtocolError.invalidCode
        }
        let fields = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 5, fields[0] == "penpad1",
              let port = Self.decimal(fields[2], digits: 5), port > 0,
              let portNumber = UInt16(exactly: port) else {
            throw PenPadProtocolError.invalidCode
        }

        let addressParts = fields[1].split(separator: ".", omittingEmptySubsequences: false)
        let octets = addressParts.compactMap { Self.decimal($0, digits: 3) }
        guard addressParts.count == 4, octets.count == 4, octets.allSatisfy({ $0 <= 255 }),
              Self.isLAN(first: octets[0], second: octets[1]) else {
            throw PenPadProtocolError.invalidAddress
        }
        guard let pin = Self.decodeHex(fields[3], byteCount: 32),
              let token = Self.decodeHex(fields[4], byteCount: 16) else {
            throw PenPadProtocolError.invalidCode
        }

        self.address = octets.map { String($0) }.joined(separator: ".")
        self.port = portNumber
        self.certificatePin = pin
        self.token = token
    }

    private static func isLAN(first: Int, second: Int) -> Bool {
        first == 10 || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 168) || (first == 169 && second == 254)
    }

    private static func decimal(_ field: Substring, digits: Int) -> Int? {
        let bytes = field.utf8
        guard (1...digits).contains(bytes.count),
              bytes.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(field)
    }

    private static func decodeHex(_ field: Substring, byteCount: Int) -> Data? {
        let bytes = Array(field.utf8)
        guard bytes.count == byteCount * 2 else { return nil }

        var result = Data(capacity: byteCount)
        for index in stride(from: 0, to: bytes.count, by: 2) {
            guard let high = hexDigit(bytes[index]), let low = hexDigit(bytes[index + 1]) else {
                return nil
            }
            result.append(high << 4 | low)
        }
        return result
    }

    private static func hexDigit(_ value: UInt8) -> UInt8? {
        switch value {
        case 48...57: return value - 48
        case 65...70: return value - 65 + 10
        case 97...102: return value - 97 + 10
        default: return nil
        }
    }
}

struct MonitorSize: Equatable, Sendable {
    let width: Int
    let height: Int
}

enum PenPhase: UInt8, Sendable {
    case hover = 1, down, drag, up, leave
}

enum InputEvent: Sendable {
    case move(dx: Int16, dy: Int16)
    case leftButton(Bool)
    case scroll(Int16)
    case pen(PenPhase, x: UInt16, y: UInt16, pressure: UInt16)

    var canDropWhenPending: Bool {
        switch self {
        case .pen(.hover, _, _, _), .pen(.drag, _, _, _): return true
        default: return false
        }
    }

    var isNoOp: Bool {
        switch self {
        case .move(dx: 0, dy: 0), .scroll(0): return true
        default: return false
        }
    }

    func supports(_ mode: PenPadMode) -> Bool {
        switch self {
        case .pen: return mode == .tablet
        default: return mode == .touchpad
        }
    }

    func coalescing(_ next: InputEvent) -> InputEvent? {
        switch (self, next) {
        case let (.move(x, y), .move(nextX, nextY)):
            guard let dx = Int16(exactly: Int(x) + Int(nextX)),
                  let dy = Int16(exactly: Int(y) + Int(nextY)) else { return nil }
            return .move(dx: dx, dy: dy)
        case let (.scroll(delta), .scroll(nextDelta)):
            guard let sum = Int16(exactly: Int(delta) + Int(nextDelta)) else { return nil }
            return .scroll(sum)
        case let (.pen(phase, _, _, _), .pen(nextPhase, _, _, _)):
            return phase == nextPhase && canDropWhenPending ? next : nil
        default:
            return nil
        }
    }
}

enum PenPadProtocolError: LocalizedError {
    case invalidCode
    case invalidAddress
    case invalidInstallID
    case invalidReply
    case rejected

    var errorDescription: String? {
        switch self {
        case .invalidCode:
            return "Windows 수신기의 연결 코드를 확인해 주세요."
        case .invalidAddress:
            return "Windows 수신기에서 로컬 네트워크 주소를 선택하고 새 연결 코드를 사용해 주세요."
        case .invalidInstallID:
            return "기기 식별 정보를 읽을 수 없습니다."
        case .invalidReply:
            return "Windows 수신기의 응답을 읽을 수 없습니다."
        case .rejected:
            return "Windows 수신기가 연결을 거절했습니다. 연결 코드와 등록된 기기를 확인해 주세요."
        }
    }
}

enum PenPadWire {
    static let replySize = 9
    static let heartbeat = Data(repeating: 0, count: 7)

    static func authorization(code: PairingCode, mode: PenPadMode, installID: Data) throws -> Data {
        guard installID.count == 16 else { throw PenPadProtocolError.invalidInstallID }
        var bytes = Data((mode == .touchpad ? "SPM3" : "SPP1").utf8)
        bytes.append(code.token)
        bytes.append(installID)
        return bytes
    }

    static func parseReply(_ data: Data) throws -> MonitorSize {
        guard data.count == replySize else { throw PenPadProtocolError.invalidReply }
        let bytes = Array(data)
        if bytes[0] == 1 { throw PenPadProtocolError.rejected }
        guard bytes[0] == 0 else { throw PenPadProtocolError.invalidReply }

        func dimension(at offset: Int) -> Int32 {
            let value = bytes[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            return Int32(bitPattern: value)
        }

        let width = dimension(at: 1)
        let height = dimension(at: 5)
        guard width > 0, height > 0 else { throw PenPadProtocolError.invalidReply }
        return MonitorSize(width: Int(width), height: Int(height))
    }

    static func encode(_ event: InputEvent) -> Data {
        switch event {
        case let .move(x, y):
            return frame(6, UInt16(bitPattern: x), UInt16(bitPattern: y))
        case .leftButton(let down):
            return frame(down ? 9 : 10)
        case .scroll(let delta):
            return frame(8, 0, UInt16(bitPattern: delta))
        case let .pen(phase, x, y, pressure):
            let force = phase == .down || phase == .drag ? min(pressure, 1024) : 0
            return frame(phase.rawValue, x, y, force)
        }
    }

    private static func frame(_ kind: UInt8, _ first: UInt16 = 0,
                              _ second: UInt16 = 0, _ third: UInt16 = 0) -> Data {
        var result = Data([kind])
        for value in [first, second, third] {
            result.append(UInt8(truncatingIfNeeded: value >> 8))
            result.append(UInt8(truncatingIfNeeded: value))
        }
        return result
    }
}
