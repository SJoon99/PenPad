import AppKit
import CoreImage

@main
final class PenPadApp: NSObject, NSApplicationDelegate {
    private let displays = NSPopUpButton(frame: .zero, pullsDown: false)
    private let mode = NSPopUpButton(frame: .zero, pullsDown: false)
    private let network = NSPopUpButton(frame: .zero, pullsDown: false)
    private let status = NSTextField(wrappingLabelWithString: "연결 대기")
    private let qr = NSImageView()
    private let qrContext = CIContext()

    private var window: NSWindow?
    private var pairing: PairingStore?
    private var receiver: Receiver?
    private var displayOptions: [MacDisplay] = []
    private var addressOptions: [LocalAddress] = []
    private var pairingCode: String?

    private lazy var connect = NSButton(title: "연결 열기", target: self, action: #selector(toggleReceiver))
    private lazy var refresh = NSButton(title: "목록 새로고침", target: self, action: #selector(refreshOptions))
    private lazy var permission = NSButton(title: "손쉬운 사용 권한", target: self, action: #selector(requestPermission))
    private lazy var copy = NSButton(title: "연결 코드 복사", target: self, action: #selector(copyCode))
    private lazy var forget = NSButton(title: "탭 등록 해제", target: self, action: #selector(resetPairing))

    private var useUSB: Bool { mode.indexOfSelectedItem == 1 }

    static func main() {
        let app = NSApplication.shared
        let delegate = PenPadApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "PenPad 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let menuItem = NSMenuItem()
        menuItem.submenu = appMenu
        let menu = NSMenu()
        menu.addItem(menuItem)
        NSApp.mainMenu = menu

        configureWindow()
        refreshOptions()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        receiver?.stop()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if receiver != nil {
            stopReceiver("모니터 구성이 바뀌었습니다. 모니터를 선택하고 다시 연결해 주세요.")
        }
        refreshOptions()
    }

    private func configureWindow() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let heading = NSTextField(labelWithString: "PenPad")
        heading.font = .systemFont(ofSize: 25, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "macOS \(version) 개발판 · 실기기 미테스트")
        subtitle.textColor = .secondaryLabelColor
        mode.addItems(withTitles: ["Wi-Fi", "Android USB"])
        mode.target = self
        mode.action = #selector(refreshControls)

        connect.keyEquivalent = "\r"
        status.textColor = .secondaryLabelColor
        qr.imageScaling = .scaleNone
        qr.setAccessibilityLabel("PenPad 연결 QR")
        let qrContainer = NSView()
        qr.translatesAutoresizingMaskIntoConstraints = false
        qrContainer.addSubview(qr)
        NSLayoutConstraint.activate([
            qrContainer.heightAnchor.constraint(equalToConstant: 240),
            qr.widthAnchor.constraint(equalToConstant: 232),
            qr.heightAnchor.constraint(equalTo: qr.widthAnchor),
            qr.centerXAnchor.constraint(equalTo: qrContainer.centerXAnchor),
            qr.centerYAnchor.constraint(equalTo: qrContainer.centerYAnchor)
        ])

        let root = NSStackView(views: [
            heading, subtitle,
            row(title: "모니터", control: displays),
            row(title: "연결 방식", control: mode),
            row(title: "PC 주소", control: network),
            NSStackView(views: [connect, refresh, permission]),
            status, qrContainer,
            NSStackView(views: [copy, forget])
        ])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false

        let frame = NSRect(x: 0, y: 0, width: 470, height: 595)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "PenPad macOS"
        window.isReleasedWhenClosed = false
        let content = NSView(frame: frame)
        window.contentView = content
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            root.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24),
            qrContainer.widthAnchor.constraint(equalTo: root.widthAnchor),
            status.widthAnchor.constraint(equalTo: root.widthAnchor)
        ])
        window.center()
        self.window = window
    }

    private func row(title: String, control: NSPopUpButton) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        control.setAccessibilityLabel(title)
        let result = NSStackView(views: [label, control])
        result.alignment = .centerY
        result.spacing = 12
        label.widthAnchor.constraint(equalToConstant: 65).isActive = true
        control.widthAnchor.constraint(equalToConstant: 315).isActive = true
        return result
    }

    @objc private func refreshOptions() {
        let oldDisplay = displayOptions.element(at: displays.indexOfSelectedItem)?.id
        let oldAddress = addressOptions.element(at: network.indexOfSelectedItem)?.address
        displayOptions = MacDisplay.available()
        addressOptions = LocalAddress.available()
        displays.removeAllItems()
        displays.addItems(withTitles: displayOptions.map { "\($0.name) · \($0.width) × \($0.height)" })
        if let index = displayOptions.firstIndex(where: { $0.id == oldDisplay }) {
            displays.selectItem(at: index)
        }
        network.removeAllItems()
        network.addItems(withTitles: addressOptions.map { "\($0.address) · \($0.interface)" })
        if let index = addressOptions.firstIndex(where: { $0.address == oldAddress }) {
            network.selectItem(at: index)
        }
        refreshControls()
    }

    @objc private func refreshControls() {
        let open = receiver != nil
        connect.title = open ? "연결 닫기" : "연결 열기"
        connect.isEnabled = open || (!displayOptions.isEmpty && (useUSB || !addressOptions.isEmpty))
        displays.isEnabled = !open
        mode.isEnabled = !open
        refresh.isEnabled = !open
        network.isEnabled = !open && !useUSB && !addressOptions.isEmpty
        copy.isEnabled = pairingCode != nil
        if !open && !useUSB && addressOptions.isEmpty {
            status.stringValue = "Wi-Fi 연결에 사용할 사설 IPv4 주소를 찾을 수 없습니다."
        }
    }

    @objc private func toggleReceiver() {
        if receiver != nil {
            stopReceiver("연결이 닫혔습니다.")
        } else {
            openReceiver()
        }
    }

    @objc private func requestPermission() {
        let trusted = MacInput.isTrusted(prompt: true)
        if receiver == nil {
            status.stringValue = trusted ? "연결을 열 수 있습니다."
                : "시스템 설정의 개인정보 보호 및 보안 → 손쉬운 사용에서 PenPad를 허용해 주세요."
        }
    }

    private func openReceiver() {
        guard MacInput.isTrusted(prompt: false) else {
            requestPermission()
            return
        }
        guard let display = displayOptions.element(at: displays.indexOfSelectedItem),
              let address = useUSB ? LocalAddress.usb : addressOptions.element(at: network.indexOfSelectedItem)?.address else {
            status.stringValue = "모니터와 연결 주소를 선택해 주세요."
            return
        }
        do {
            let pairing = try self.pairing ?? PairingStore()
            self.pairing = pairing
            let active = try Receiver(address: address, display: display, pairing: pairing) { [weak self] state in
                guard let self else { return }
                switch state {
                case .listening:
                    self.showCode(pairing.code(address: address))
                    self.status.stringValue = self.useUSB
                        ? "USB 연결 대기 중 · Android 탭에서 USB를 선택해 주세요."
                        : "Wi-Fi 연결 대기 중 · 탭에서 QR을 스캔하세요."
                case .connected(let mode):
                    self.status.stringValue = mode == .pen ? "탭 연결됨 · 펜 태블릿" : "탭 연결됨 · 터치패드"
                case .failed(let reason):
                    self.stopReceiver("연결을 열 수 없습니다. \(reason)")
                }
            }
            receiver = active
            status.stringValue = "연결을 여는 중…"
            refreshControls()
            active.start()
        } catch {
            stopReceiver(error.localizedDescription)
        }
    }

    private func stopReceiver(_ message: String) {
        receiver?.stop()
        receiver = nil
        showCode(nil)
        refreshControls()
        status.stringValue = message
    }

    @objc private func copyCode() {
        guard let pairingCode else { return }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        if clipboard.setString(pairingCode, forType: .string) {
            status.stringValue = "연결 코드를 복사했습니다."
        }
    }

    @objc private func resetPairing() {
        let reopen = receiver != nil
        stopReceiver("탭 등록을 해제하는 중…")
        do {
            let pairing = try self.pairing ?? PairingStore()
            self.pairing = pairing
            try pairing.reset()
            status.stringValue = "탭 등록을 해제했습니다. 새 연결 코드를 사용해 주세요."
            if reopen { openReceiver() }
        } catch {
            status.stringValue = error.localizedDescription
        }
    }

    private func showCode(_ code: String?) {
        if pairingCode != code {
            pairingCode = code
            qr.image = code.flatMap(makeQR)
            copy.isEnabled = code != nil
        }
    }

    private func makeQR(_ code: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator", parameters: [
            "inputMessage": Data(code.utf8), "inputCorrectionLevel": "M"
        ]), let output = filter.outputImage else { return nil }
        let margin: CGFloat = 4
        let codeWithMargin = output.transformed(by: CGAffineTransform(translationX: margin, y: margin))
        let bounds = output.extent.insetBy(dx: -margin, dy: -margin).offsetBy(dx: margin, dy: margin)
        let background = CIImage(color: .white).cropped(to: bounds)
        let width = floor(232 / bounds.width) * bounds.width
        let scale = width / bounds.width
        let drawing = codeWithMargin.composited(over: background)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let image = qrContext.createCGImage(drawing, from: drawing.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: width, height: width))
    }
}

private extension Array {
    func element(at index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
