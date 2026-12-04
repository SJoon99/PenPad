import CryptoKit
import Darwin
import Foundation
import Security

final class PairingStore {
    private struct State: Codable {
        let certificateBundle: Data
        let passphrase: String
        var token: Data
        var device: Data?
    }

    private enum StateError: LocalizedError {
        case invalidState
        case privatePermissions
        case certificate
        case locked

        var errorDescription: String? {
            switch self {
            case .invalidState: return "저장된 탭 등록 정보를 읽을 수 없습니다."
            case .privatePermissions: return "PenPad 설정 폴더와 파일의 소유자·권한을 확인해 주세요."
            case .certificate: return "보안 연결 인증서를 준비할 수 없습니다."
            case .locked: return "다른 PenPad 수신기에서 등록 정보를 사용하고 있습니다."
            }
        }
    }

    let identity: SecIdentity
    private let fingerprint: String
    private let stateFile: URL
    private let lock: Int32
    private var state: State

    init() throws {
        let files = FileManager.default
        let appSupport = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                       appropriateFor: nil, create: true)
        let directory = appSupport.appendingPathComponent("PenPad Receiver", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        try Self.requirePrivate(directory, type: .typeDirectory)
        let lockFile = directory.appendingPathComponent("pairing.lock")
        let descriptor = open(lockFile.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw StateError.privatePermissions }
        var ownsLock = false
        defer {
            if !ownsLock { close(descriptor) }
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw StateError.locked }
        stateFile = directory.appendingPathComponent("pairing.json")

        var stored: State
        let existing = files.fileExists(atPath: stateFile.path)
        if existing {
            try Self.requirePrivate(stateFile, type: .typeRegular)
            stored = try JSONDecoder().decode(State.self, from: Data(contentsOf: stateFile))
            guard stored.token.count == 16, (stored.device?.count ?? 16) == 16 else {
                throw StateError.invalidState
            }
        } else {
            stored = try Self.createState(in: directory)
        }

        var (loadedIdentity, certificate) = try Self.loadIdentity(stored)
        let now = Date()
        guard let notBefore = SecCertificateCopyNotValidBeforeDate(certificate),
              let notAfter = SecCertificateCopyNotValidAfterDate(certificate),
              (notBefore as Date) <= now else {
            throw StateError.certificate
        }
        let needsRenewal = now >= (notAfter as Date)
        if needsRenewal {
            stored = try Self.createState(in: directory)
            (loadedIdentity, certificate) = try Self.loadIdentity(stored)
        }
        if !existing || needsRenewal {
            try Self.write(stored, to: stateFile)
        }
        state = stored
        identity = loadedIdentity
        fingerprint = Wire.hex(SHA256.hash(data: SecCertificateCopyData(certificate) as Data))
        lock = descriptor
        ownsLock = true
    }

    deinit {
        close(lock)
    }

    func code(address: String) -> String {
        "penpad1:\(address):\(Wire.port):\(fingerprint):\(Wire.hex(state.token))"
    }

    func authorize(_ hello: Wire.Hello) throws -> Bool {
        guard Wire.equal(hello.token, state.token) else { return false }
        if let device = state.device {
            return Wire.equal(hello.device, device)
        }
        var next = state
        next.device = hello.device
        try Self.write(next, to: stateFile)
        state = next
        return true
    }

    func reset() throws {
        var next = state
        next.token = Self.random(size: .bits128)
        next.device = nil
        try Self.write(next, to: stateFile)
        state = next
    }

    private static func requirePrivate(_ url: URL, type: FileAttributeType) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == type,
              let owner = attrs[.ownerAccountID] as? NSNumber, owner.uint32Value == getuid(),
              let mode = attrs[.posixPermissions] as? NSNumber, mode.intValue & 0o077 == 0 else {
            throw StateError.privatePermissions
        }
    }

    private static func random(size: SymmetricKeySize) -> Data {
        SymmetricKey(size: size).withUnsafeBytes { Data($0) }
    }

    private static func write(_ state: State, to file: URL) throws {
        let data = try JSONEncoder().encode(state)
        let directory = file.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(UUID().uuidString)
        let files = FileManager.default
        defer { try? files.removeItem(at: temporary) }
        guard files.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0 else {
            throw StateError.privatePermissions
        }
    }

    private static func createState(in directory: URL) throws -> State {
        let files = FileManager.default
        let temp = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: temp, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: temp) }

        // A separate config works with the LibreSSL version shipped on macOS.
        let config = temp.appendingPathComponent("certificate.conf")
        let text = """
        [req]
        prompt = no
        distinguished_name = name
        x509_extensions = usage

        [name]
        CN = PenPad Receiver

        [usage]
        basicConstraints = critical,CA:FALSE
        keyUsage = critical,digitalSignature,keyEncipherment
        extendedKeyUsage = serverAuth
        """
        try text.write(to: config, atomically: true, encoding: .utf8)
        let key = temp.appendingPathComponent("key.pem").path
        let cert = temp.appendingPathComponent("certificate.pem").path
        let bundle = temp.appendingPathComponent("receiver.p12")
        let passphrase = Wire.hex(random(size: .bits256))
        try openssl(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "1825",
                     "-config", config.path, "-keyout", key, "-out", cert], passphrase: passphrase)
        try openssl(["pkcs12", "-export", "-inkey", key, "-in", cert, "-out", bundle.path,
                     "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES",
                     "-macalg", "sha1", "-passout", "env:PENPAD_PASSPHRASE"], passphrase: passphrase)
        return State(certificateBundle: try Data(contentsOf: bundle), passphrase: passphrase,
                     token: random(size: .bits128))
    }

    private static func openssl(_ arguments: [String], passphrase: String) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        task.arguments = arguments
        task.environment = ["PENPAD_PASSPHRASE": passphrase]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw StateError.certificate }
    }

    private static func loadIdentity(_ state: State) throws -> (SecIdentity, SecCertificate) {
        let options = [kSecImportExportPassphrase as String: state.passphrase,
                       kSecImportToMemoryOnly as String: true] as [String: Any]
        var imported: CFArray?
        let status = SecPKCS12Import(state.certificateBundle as CFData, options as CFDictionary, &imported)
        guard status == errSecSuccess, let items = imported as? [[String: Any]],
              let item = items.first?[kSecImportItemIdentity as String] as CFTypeRef?,
              CFGetTypeID(item) == SecIdentityGetTypeID() else {
            throw StateError.certificate
        }

        // A checked Core Foundation identity is the public output type of SecPKCS12Import.
        let identity = item as! SecIdentity
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess,
              let certificate else {
            throw StateError.certificate
        }
        return (identity, certificate)
    }
}
