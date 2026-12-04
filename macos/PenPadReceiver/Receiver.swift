import Darwin
import Foundation
import Network
import Security

struct LocalAddress {
    let address: String
    let interface: String

    static let usb = "127.0.0.1"

    static func available() -> [Self] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let list else { return [] }
        defer { freeifaddrs(list) }

        var addresses: [String: Self] = [:]
        var entry: UnsafeMutablePointer<ifaddrs>? = list
        while let current = entry {
            let info = current.pointee
            entry = info.ifa_next
            guard let socket = info.ifa_addr, socket.pointee.sa_family == AF_INET,
                  info.ifa_flags & UInt32(IFF_UP) != 0 else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host,
                              socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let address = String(cString: host)
            if Wire.isPrivateAddress(address) {
                addresses[address] = Self(address: address, interface: String(cString: info.ifa_name))
            }
        }
        return addresses.values.sorted {
            let first = ($0.interface.hasPrefix("en") ? 0 : 1, $0.interface, $0.address)
            let second = ($1.interface.hasPrefix("en") ? 0 : 1, $1.interface, $1.address)
            return first < second
        }
    }
}

// Network callbacks, input and pairing state are all confined to the main queue.
final class Receiver {
    enum Status {
        case listening
        case connected(Wire.Mode)
        case failed(String)
    }

    private enum SetupError: LocalizedError {
        case invalidOptions

        var errorDescription: String? { "수신기 주소 또는 모니터를 설정할 수 없습니다." }
    }

    private let listener: NWListener
    private let address: IPv4Address
    private let usb: Bool
    private let pairing: PairingStore
    private let input: MacInput
    private let reply: Data
    private let onStatus: (Status) -> Void
    private let timeout: DispatchSourceTimer
    private var client: NWConnection?
    private var stopped = false
    private var authorized = false

    init(address: String, display: MacDisplay, pairing: PairingStore,
         onStatus: @escaping (Status) -> Void) throws {
        let usb = address == LocalAddress.usb
        guard (usb || Wire.isPrivateAddress(address)), let address = IPv4Address(address),
              let port = NWEndpoint.Port(rawValue: Wire.port),
              UInt32(exactly: display.width) != nil, display.width > 0,
              UInt32(exactly: display.height) != nil, display.height > 0,
              let identity = sec_identity_create(pairing.identity) else {
            throw SetupError.invalidOptions
        }
        self.address = address
        self.usb = usb
        self.pairing = pairing
        self.onStatus = onStatus
        input = MacInput(display: display)
        reply = Wire.reply(width: display.width, height: display.height)

        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, identity)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(address), port: port)
        params.acceptLocalOnly = true
        if usb {
            params.requiredInterfaceType = .loopback
        }
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        listener = try NWListener(using: params)
        timeout = DispatchSource.makeTimerSource(queue: .main)
        timeout.schedule(deadline: .distantFuture)
        timeout.setEventHandler { [weak self] in self?.closeClient() }
        timeout.resume()
    }

    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready:
                self.onStatus(.listening)
            case .failed(let error), .waiting(let error):
                self.stop()
                self.onStatus(.failed(error.localizedDescription))
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else {
                connection.cancel()
                return
            }
            self.accept(connection)
        }
        listener.start(queue: .main)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        closeClient()
        timeout.cancel()
        listener.cancel()
    }

    private func accept(_ connection: NWConnection) {
        guard !stopped, client == nil,
              case .hostPort(host: .ipv4(let remote), port: _) = connection.endpoint,
              usb ? remote.debugDescription == LocalAddress.usb
                  : Wire.isPrivateAddress(remote.debugDescription) else {
            connection.cancel()
            return
        }
        client = connection
        refreshTimeout()
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.client === connection else { return }
            switch state {
            case .ready:
                if let endpoint = connection.currentPath?.localEndpoint,
                   case .hostPort(host: .ipv4(let local), port: _) = endpoint, local != self.address {
                    self.closeClient()
                    return
                }
                self.readHello(connection)
            case .waiting, .failed, .cancelled:
                self.closeClient()
            default:
                break
            }
        }
        connection.start(queue: .main)
    }

    private func readHello(_ connection: NWConnection) {
        receive(Wire.helloSize, from: connection) { [weak self] data in
            guard let self else { return }
            guard let hello = Wire.Hello(data) else {
                self.closeClient()
                return
            }
            guard MacInput.isTrusted(prompt: false) else {
                self.stop()
                self.onStatus(.failed("손쉬운 사용에서 PenPad 권한을 허용해 주세요."))
                return
            }
            do {
                if try self.pairing.authorize(hello) {
                    self.authorized = true
                    self.send(self.reply, to: connection) { [weak self] in
                        guard let self else { return }
                        self.onStatus(.connected(hello.mode))
                        self.readEvent(connection, mode: hello.mode)
                    }
                } else {
                    self.send(Wire.rejected, to: connection) { [weak self] in self?.closeClient() }
                }
            } catch {
                self.stop()
                self.onStatus(.failed(error.localizedDescription))
            }
        }
    }

    private func readEvent(_ connection: NWConnection, mode: Wire.Mode) {
        refreshTimeout()
        receive(Wire.frameSize, from: connection) { [weak self] data in
            guard let self else { return }
            guard let event = Wire.Event(data, mode: mode) else {
                self.closeClient()
                return
            }
            switch event {
            case .heartbeat:
                if !MacInput.isTrusted(prompt: false) {
                    self.stop()
                    self.onStatus(.failed("손쉬운 사용에서 PenPad 권한을 허용해 주세요."))
                    return
                }
            case .move(let dx, let dy): self.input.move(dx: dx, dy: dy)
            case .click: self.input.click()
            case .scroll(let units): self.input.scroll(units: units)
            case .button(let pressed): self.input.button(pressed: pressed)
            case .pen(let kind, let x, let y, let pressure):
                self.input.pen(kind: kind, x: x, y: y, pressure: pressure)
            }
            self.readEvent(connection, mode: mode)
        }
    }

    private func receive(_ count: Int, from connection: NWConnection, consume: @escaping (Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) {
            [weak self, weak connection] data, _, _, error in
            guard let self, let connection, self.client === connection else { return }
            guard error == nil, let data, data.count == count else {
                self.closeClient()
                return
            }
            consume(data)
        }
    }

    private func send(_ data: Data, to connection: NWConnection, completion: @escaping () -> Void) {
        connection.send(content: data, completion: .contentProcessed { [weak self, weak connection] error in
            guard let self, let connection, self.client === connection else { return }
            if error == nil {
                completion()
            } else {
                self.closeClient()
            }
        })
    }

    private func refreshTimeout() {
        timeout.schedule(deadline: .now() + .seconds(5))
    }

    private func closeClient() {
        let connection = client
        client = nil
        connection?.cancel()
        timeout.schedule(deadline: .distantFuture)
        if authorized {
            authorized = false
            input.reset()
            if !stopped {
                onStatus(.listening)
            }
        }
    }
}
