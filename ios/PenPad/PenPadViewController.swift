import AVFoundation
import Security
import UIKit
import VisionKit

final class PenPadViewController: UIViewController, UITextFieldDelegate, DataScannerViewControllerDelegate {
    private let defaults = UserDefaults.standard
    private var link: PenConnection?
    private var attempt = 0
    private var pad: PenPadView?
    private var pairField: UITextField?
    private var notice: UILabel?
    private var enteredCode = ""

    private var version: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return value.map { "v\($0)" } ?? ""
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        enteredCode = DeviceData.savedCode ?? ""
        showSettings()
    }

    private func showSettings(message: String? = nil) {
        let content = makeSettingsColumn()
        let title = label("PenPad \(version)", style: .largeTitle)
        content.addArrangedSubview(title)
        let subtitle = label("iPadOS 개발판 · 실기기 미테스트", style: .subheadline, color: .secondaryLabel)
        content.addArrangedSubview(subtitle)
        content.setCustomSpacing(28, after: subtitle)

        let modes = UISegmentedControl(items: ["터치패드", "펜 태블릿"])
        modes.selectedSegmentIndex = savedMode.rawValue
        modes.accessibilityLabel = "입력 모드"
        modes.addTarget(self, action: #selector(selectMode(_:)), for: .valueChanged)
        content.addArrangedSubview(modes)
        content.addArrangedSubview(label("같은 네트워크에서 Windows 수신기의 연결을 열고 QR을 스캔하세요.",
                                         style: .body, color: .secondaryLabel))

        let field = UITextField()
        field.borderStyle = .roundedRect
        field.placeholder = "연결 코드"
        field.accessibilityLabel = "연결 코드"
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.keyboardType = .asciiCapable
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.isSecureTextEntry = true
        field.returnKeyType = .go
        field.delegate = self
        field.text = enteredCode
        pairField = field
        content.addArrangedSubview(field)

        let actions = UIStackView(arrangedSubviews: [
            button("붙여넣기", action: #selector(pasteCode)),
            button("QR 스캔", action: #selector(scanCode)),
            button("연결", action: #selector(connect), prominent: true),
        ])
        actions.spacing = 10
        actions.distribution = .fillEqually
        content.addArrangedSubview(actions)

        let notice = label("", style: .footnote, color: .systemRed)
        self.notice = notice
        content.addArrangedSubview(notice)
        showMessage(message)
    }

    private var savedMode: PenPadMode {
        PenPadMode(rawValue: defaults.integer(forKey: "inputMode")) ?? .touchpad
    }

    @objc private func selectMode(_ control: UISegmentedControl) {
        defaults.set(control.selectedSegmentIndex, forKey: "inputMode")
    }

    @objc private func pasteCode() {
        guard let text = UIPasteboard.general.string else {
            showMessage("클립보드에 연결 코드가 없습니다.")
            return
        }
        pairField?.text = text
        showMessage(nil)
    }

    @objc private func connect() {
        guard link == nil else { return }
        enteredCode = (pairField?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let code: PairingCode
        let identity: Data
        do {
            code = try PairingCode(parsing: enteredCode)
            identity = try DeviceData.installID()
        } catch {
            showMessage(error.localizedDescription)
            return
        }

        view.endEditing(true)
        let mode = savedMode
        let submittedCode = enteredCode
        attempt += 1
        let current = attempt
        let connection = PenConnection(code: code, mode: mode, installID: identity, onConnected: { [weak self] monitor in
            guard let self, self.attempt == current, let link = self.link else { return }
            DeviceData.saveCode(submittedCode)
            self.showPad(mode: mode, monitor: monitor, link: link)
        }, onDisconnected: { [weak self] message in
            guard let self, self.attempt == current else { return }
            self.disconnect(message: message)
        })
        link = connection
        let waiting = makeSettingsColumn()
        let progress = UIActivityIndicatorView(style: .medium)
        progress.startAnimating()
        waiting.addArrangedSubview(progress)
        waiting.addArrangedSubview(label("Windows 수신기 연결 중", style: .headline))
        waiting.addArrangedSubview(button("취소", action: #selector(cancelConnection)))
        connection.start()
    }

    private func showPad(mode: PenPadMode, monitor: MonitorSize, link: PenConnection) {
        clearContent()
        let area = PenPadView(mode: mode, monitor: monitor) { [weak link] event in link?.send(event) }
        let modeName = mode == .touchpad ? "터치패드" : "\(monitor.width) × \(monitor.height)"
        let status = label("연결됨 · \(modeName) · \(version)", style: .subheadline, color: .secondaryLabel)
        let spacer = UIView()
        let controls = UIStackView(arrangedSubviews: [status, spacer,
                                                     button("연결 끊기", action: #selector(cancelConnection))])
        controls.spacing = 12
        controls.alignment = .center
        let content = UIStackView(arrangedSubviews: [controls, area])
        content.axis = .vertical
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        view.addSubview(content)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: safe.topAnchor),
            content.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        ])
        pad = area
    }

    func releaseInput() {
        pad?.releaseInput()
    }

    func disconnectIfNeeded() {
        guard link != nil else { return }
        disconnect()
    }

    @objc private func cancelConnection() {
        disconnect()
    }

    private func disconnect(message: String? = nil) {
        attempt += 1
        releaseInput()
        link?.close()
        link = nil
        showSettings(message: message)
    }

    private func clearContent() {
        pad = nil
        pairField = nil
        notice = nil
        view.subviews.forEach { $0.removeFromSuperview() }
        view.backgroundColor = .systemBackground
    }

    private func makeSettingsColumn() -> UIStackView {
        clearContent()
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        let safe = view.safeAreaLayoutGuide
        let availableWidth = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        availableWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 36),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            content.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualTo: 520),
            content.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            availableWidth,
        ])
        return content
    }

    private func showMessage(_ message: String?) {
        notice?.text = message
        notice?.isHidden = message == nil
    }

    private func label(_ text: String, style: UIFont.TextStyle, color: UIColor = .label) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func button(_ title: String, action: Selector, prominent: Bool = false) -> UIButton {
        var configuration: UIButton.Configuration = prominent ? .filled() : .tinted()
        configuration.title = title
        let button = UIButton(configuration: configuration)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        connect()
        return true
    }

    @objc private func scanCode() {
        guard DataScannerViewController.isSupported else {
            showMessage("이 기기에서는 연결 코드를 붙여넣어 주세요.")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentScanner()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.presentScanner() }
                    else { self?.showMessage("카메라를 사용할 수 없습니다. 연결 코드를 붙여넣어 주세요.") }
                }
            }
        default:
            showMessage("카메라를 사용할 수 없습니다. 연결 코드를 붙여넣어 주세요.")
        }
    }

    private func presentScanner() {
        guard link == nil, presentedViewController == nil else { return }
        guard DataScannerViewController.isAvailable else {
            showMessage("카메라를 사용할 수 없습니다. 연결 코드를 붙여넣어 주세요.")
            return
        }
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                qualityLevel: .balanced, isHighlightingEnabled: true)
        scanner.delegate = self
        scanner.navigationItem.title = "연결 QR 스캔"
        scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                                  target: self, action: #selector(closeScanner))
        let controller = UINavigationController(rootViewController: scanner)
        present(controller, animated: true) { [weak self, weak scanner] in
            do { try scanner?.startScanning() }
            catch { self?.scannerUnavailable() }
        }
    }

    @objc private func closeScanner() {
        let navigation = presentedViewController as? UINavigationController
        (navigation?.topViewController as? DataScannerViewController)?.stopScanning()
        navigation?.dismiss(animated: true)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                     allItems: [RecognizedItem]) {
        for item in addedItems {
            guard case let .barcode(code) = item, let text = code.payloadStringValue,
                  (try? PairingCode(parsing: text)) != nil else { continue }
            pairField?.text = text
            showMessage(nil)
            closeScanner()
            return
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController,
                     becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        scannerUnavailable()
    }

    private func scannerUnavailable() {
        closeScanner()
        showMessage("QR을 스캔할 수 없습니다. 연결 코드를 붙여넣어 주세요.")
    }
}

private enum DeviceData {
    private static let service = "com.personal.penpad.ios"

    static var savedCode: String? {
        guard let data = try? read("pairing-code") else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func saveCode(_ code: String) {
        try? write(Data(code.utf8), for: "pairing-code")
    }

    static func installID() throws -> Data {
        if let data = try read("install-id") {
            guard data.count == 16 else { throw StorageError.unavailable }
            return data
        }
        var data = Data(count: 16)
        let status = data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let base = bytes.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, bytes.count, base)
        }
        guard status == errSecSuccess else { throw StorageError.unavailable }
        try write(data, for: "install-id")
        return data
    }

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func read(_ account: String) throws -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw StorageError.unavailable }
        return data
    }

    private static func write(_ data: Data, for account: String) throws {
        let key = query(account)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw StorageError.unavailable }
        var request = key
        request[kSecValueData as String] = data
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else { throw StorageError.unavailable }
    }

    private enum StorageError: LocalizedError {
        case unavailable

        var errorDescription: String? { "이 iPad의 연결 정보를 저장하거나 읽을 수 없습니다." }
    }
}
