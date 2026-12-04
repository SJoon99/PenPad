import Foundation

enum Wire {
    static let port: UInt16 = 47123
    static let helloSize = 36
    static let frameSize = 7

    enum Mode: String {
        case pen = "SPP1"
        case mouse = "SPM1"
        case wheel = "SPM2"
        case drag = "SPM3"
    }

    struct Hello {
        let mode: Mode
        let token: Data
        let device: Data

        init?(_ data: Data) {
            guard data.count == Wire.helloSize,
                  let mode = Mode(rawValue: String(decoding: data.prefix(4), as: UTF8.self)) else {
                return nil
            }
            self.mode = mode
            token = Data(data.dropFirst(4).prefix(16))
            device = Data(data.suffix(16))
        }
    }

    enum Event: Equatable {
        case heartbeat
        case move(Int, Int)
        case click
        case scroll(Int)
        case button(Bool)
        case pen(UInt8, UInt16, UInt16, UInt16)

        init?(_ data: Data, mode: Mode) {
            guard data.count == Wire.frameSize else { return nil }
            let bytes = Array(data)
            let kind = bytes[0]
            let x = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
            let y = UInt16(bytes[3]) << 8 | UInt16(bytes[4])
            let pressure = UInt16(bytes[5]) << 8 | UInt16(bytes[6])

            if mode == .pen {
                if kind == 0 {
                    self = .heartbeat
                } else if kind <= 5 && pressure <= 1024 {
                    self = .pen(kind, x, y, pressure)
                } else {
                    return nil
                }
                return
            }

            guard pressure == 0 else { return nil }
            switch kind {
            case 0 where x == 0 && y == 0: self = .heartbeat
            case 6: self = .move(Int(Int16(bitPattern: x)), Int(Int16(bitPattern: y)))
            case 7 where x == 0 && y == 0: self = .click
            case 8 where (mode == .wheel || mode == .drag) && x == 0 && y != 0:
                self = .scroll(Int(Int16(bitPattern: y)))
            case 9 where mode == .drag && x == 0 && y == 0: self = .button(true)
            case 10 where mode == .drag && x == 0 && y == 0: self = .button(false)
            default: return nil
            }
        }
    }

    static func reply(width: Int, height: Int) -> Data {
        var result = Data([0])
        for dimension in [width, height] {
            var encoded = UInt32(dimension).bigEndian
            withUnsafeBytes(of: &encoded) { result.append(contentsOf: $0) }
        }
        return result
    }

    static let rejected = Data([1, 0, 0, 0, 0, 0, 0, 0, 0])

    static func isPrivateAddress(_ address: String) -> Bool {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4 else { return false }
        return bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
            || (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 169 && bytes[1] == 254)
    }

    static func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func equal(_ a: Data, _ b: Data) -> Bool {
        a.count == b.count && zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
