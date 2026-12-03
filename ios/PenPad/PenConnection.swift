import CoreFoundation
import CryptoKit
import Dispatch
import Foundation
import Network
import Security

final class PenConnection: @unchecked Sendable {
    private enum State: Equatable {
        case idle, connecting, authorizing, active, closed
    }

    private static let pendingFrameLimit = 128

    private let code: PairingCode
    private let mode: PenPadMode
    private let installID: Data
    private let onConnected: (MonitorSize) -> Void
    private let onDisconnected: (String?) -> Void
    private let queue = DispatchQueue(label: "PenPad.connection")

    // All transport state belongs to the connection queue. UI callbacks use the main queue.
    private var state: State = .idle
    private var connection: NWConnection?
    private var connectTimeout: DispatchWorkItem?
    private var heartbeat: DispatchSourceTimer?
    private var writingSince: DispatchTime?
    private var pending: [InputEvent] = []

    init(code: PairingCode, mode: PenPadMode, installID: Data,
         onConnected: @escaping (MonitorSize) -> Void,
         onDisconnected: @escaping (String?) -> Void) {
        self.code = code
        self.mode = mode
        self.installID = installID
        self.onConnected = onConnected
        self.onDisconnected = onDisconnected
    }

    deinit {
        connectTimeout?.cancel()
        heartbeat?.cancel()
        connection?.cancel()
    }

    func start() {
        queue.async { [weak self] in self?.connect() }
    }

    func send(_ event: InputEvent) {
        guard event.supports(mode), !event.isNoOp else { return }
        queue.sync {
            guard state == .active else { return }
            if let combined = pending.last?.coalescing(event) {
                pending.removeLast()
                if !combined.isNoOp { pending.append(combined) }
            } else if pending.count < Self.pendingFrameLimit {
                pending.append(event)
            } else if !event.canDropWhenPending {
                finish("입력 전송이 지연되어 연결을 끊었습니다.")
                return
            }
            sendPending()
        }
    }

    func close() {
        queue.async { [weak self] in self?.finish(nil) }
    }

    private func connect() {
        guard state == .idle else { return }
        guard let host = IPv4Address(code.address), let port = NWEndpoint.Port(rawValue: code.port) else {
            finish(PenPadProtocolError.invalidAddress.localizedDescription)
            return
        }
        let authorization: Data
        do {
            authorization = try PenPadWire.authorization(code: code, mode: mode, installID: installID)
        } catch {
            finish(error.localizedDescription)
            return
        }

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_peer_authentication_required(tls.securityProtocolOptions, true)
        let pin = code.certificatePin
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            complete(Self.matchesPinnedLeaf(trust, pin: pin))
        }, queue)

        let transport = NWConnection(host: .ipv4(host), port: port, using: NWParameters(tls: tls, tcp: tcp))
        connection = transport
        state = .connecting
        transport.stateUpdateHandler = { [weak self] newState in
            self?.stateChanged(newState, authorization: authorization)
        }

        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.state == .connecting || self.state == .authorizing else { return }
            self.finish("PC에 연결할 수 없습니다. 수신기와 로컬 네트워크 접근 권한을 확인해 주세요.")
        }
        connectTimeout = timeout
        queue.asyncAfter(deadline: .now() + .seconds(8), execute: timeout)
        transport.start(queue: queue)
    }

    private static func matchesPinnedLeaf(_ trust: sec_trust_t, pin: Data) -> Bool {
        let certificateTrust = sec_trust_copy_ref(trust).takeRetainedValue()
        guard SecTrustSetNetworkFetchAllowed(certificateTrust, false) == errSecSuccess,
              let leaf = (SecTrustCopyCertificateChain(certificateTrust) as? [SecCertificate])?.first,
              let notBefore = SecCertificateCopyNotValidBeforeDate(leaf),
              let notAfter = SecCertificateCopyNotValidAfterDate(leaf) else { return false }

        // The receiver's self-signed leaf is identified by the SHA-256 fingerprint in the QR.
        let fingerprint = Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data))
        let now = Date().timeIntervalSinceReferenceDate
        return fingerprint == pin && CFDateGetAbsoluteTime(notBefore) <= now
            && now <= CFDateGetAbsoluteTime(notAfter)
    }

    private func stateChanged(_ newState: NWConnection.State, authorization: Data) {
        switch newState {
        case .ready:
            guard state == .connecting, let connection else { return }
            state = .authorizing
            connection.send(content: authorization, completion: .contentProcessed { [weak self] error in
                guard let self, self.state == .authorizing else { return }
                if error != nil {
                    self.finish("Windows 수신기에 연결 코드를 보낼 수 없습니다.")
                } else {
                    self.readReply()
                }
            })
        case .waiting:
            if connection?.currentPath?.unsatisfiedReason == .localNetworkDenied {
                finish("설정에서 PenPad의 로컬 네트워크 접근을 허용해 주세요.")
            } else if state == .active {
                finish("PC 연결이 끊겼습니다.")
            }
        case .failed(let error):
            if case .tls = error {
                finish("PC의 보안 연결을 확인할 수 없습니다. Windows 수신기의 최신 QR을 사용해 주세요.")
            } else {
                finish("PC 연결이 끊겼습니다. Windows 수신기와 네트워크를 확인해 주세요.")
            }
        case .cancelled:
            finish(nil)
        default:
            break
        }
    }

    private func readReply() {
        connection?.receive(minimumIncompleteLength: PenPadWire.replySize, maximumLength: PenPadWire.replySize) {
            [weak self] data, _, complete, error in
            guard let self, self.state == .authorizing else { return }
            guard let data, error == nil else {
                self.finish(PenPadProtocolError.invalidReply.localizedDescription)
                return
            }
            do {
                let size = try PenPadWire.parseReply(data)
                guard !complete else { throw PenPadProtocolError.invalidReply }
                self.activate(size)
            } catch {
                self.finish(error.localizedDescription)
            }
        }
    }

    private func activate(_ size: MonitorSize) {
        state = .active
        connectTimeout?.cancel()
        connectTimeout = nil

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.tick() }
        heartbeat = timer
        timer.activate()

        // After authorizing, the receiver sends no more application bytes.
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
            guard let self, self.state == .active else { return }
            self.finish("PC 연결이 끊겼습니다.")
        }
        DispatchQueue.main.async { [onConnected] in onConnected(size) }
    }

    private func tick() {
        guard state == .active else { return }
        if let start = writingSince {
            if DispatchTime.now() >= start + .seconds(5) {
                finish("입력 전송이 지연되어 연결을 끊었습니다.")
            }
        } else if pending.isEmpty {
            write(PenPadWire.heartbeat)
        } else {
            sendPending()
        }
    }

    private func sendPending() {
        guard writingSince == nil, !pending.isEmpty else { return }
        write(PenPadWire.encode(pending.removeFirst()))
    }

    private func write(_ data: Data) {
        guard let connection else { return }
        writingSince = .now()
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self, self.state == .active else { return }
            self.writingSince = nil
            if error != nil {
                self.finish("입력을 보낼 수 없습니다. PC 연결을 확인해 주세요.")
            } else {
                self.sendPending()
            }
        })
    }

    private func finish(_ reason: String?) {
        guard state != .closed else { return }
        state = .closed
        connectTimeout?.cancel()
        connectTimeout = nil
        heartbeat?.cancel()
        heartbeat = nil
        pending.removeAll()
        writingSince = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        DispatchQueue.main.async { [onDisconnected] in onDisconnected(reason) }
    }
}
