import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let queue = MessageQueue()
    private var server: LocalServer?
    private var current: ApprovalWindow?
    private var snoozed = Set<String>()
    private var sending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let token = Config.loadOrCreateToken()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bubble.left.and.text.bubble.right",
                                           accessibilityDescription: "WA Bridge")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        queue.onChange = { [weak self] in self?.refreshStatus() }
        let server = LocalServer(token: token) { [weak self] request in
            self?.route(request) ?? .error(500, "app encerrando")
        }
        do {
            try server.start()
            self.server = server
        } catch {
            let alert = NSAlert()
            alert.messageText = "WA Bridge não conseguiu abrir a porta \(Config.port)"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        _ = WhatsAppSender.isTrusted(prompt: true)
        refreshStatus()
        showNextIfIdle()
    }

    // MARK: - API

    private func route(_ request: HTTPRequest) -> HTTPResponse {
        let parts = request.path.split(separator: "/").map(String.init)
        switch (request.method, parts.count) {
        case ("GET", 1) where parts[0] == "health":
            return .json(Health(ok: true, accessibility: WhatsAppSender.isTrusted(prompt: false),
                                pending: queue.pending.count, version: Self.version))
        case ("GET", 2) where parts[0] == "debug" && parts[1] == "whatsapp":
            return .json(AXInspector.dump())
        case ("POST", 1) where parts[0] == "messages":
            do {
                let new = try MessageQueue.decoder.decode(NewMessage.self, from: request.body)
                let message = try queue.add(new)
                DispatchQueue.main.async { self.showNextIfIdle(alert: true) }
                return .json(message, status: 201)
            } catch let error as ValidationError {
                return .error(400, error.message)
            } catch {
                return .error(400, "JSON inválido: \(error.localizedDescription)")
            }
        case ("GET", 1) where parts[0] == "messages":
            let status = request.query["status"].flatMap(MessageStatus.init(rawValue:))
            let leadId = request.query["leadId"].flatMap { Int($0) }
            return .json(queue.list(status: status, unacked: request.query["unacked"] == "1", leadId: leadId))
        case ("GET", 2) where parts[0] == "messages":
            guard let message = queue.get(parts[1]) else { return .error(404, "mensagem não encontrada") }
            return .json(message)
        case ("POST", 3) where parts[0] == "messages" && parts[2] == "ack":
            guard let message = queue.update(parts[1], { $0.acked = true }) else { return .error(404, "mensagem não encontrada") }
            return .json(message)
        case ("DELETE", 2) where parts[0] == "messages":
            guard let message = queue.get(parts[1]) else { return .error(404, "mensagem não encontrada") }
            guard message.status == .pending else { return .error(409, "só mensagem pendente pode ser cancelada") }
            let updated = queue.update(parts[1]) { $0.status = .cancelled; $0.decidedAt = Date() }
            if current?.messageId == message.id {
                current?.close()
                current = nil
                showNextIfIdle()
            }
            return .json(updated)
        default:
            return .error(404, "rota não encontrada")
        }
    }

    private struct Health: Encodable {
        let ok: Bool
        let accessibility: Bool
        let pending: Int
        let version: String
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    // MARK: - Aprovação

    private func showNextIfIdle(alert: Bool = false) {
        guard current == nil, !sending else { return }
        guard let next = queue.pending.first(where: { !snoozed.contains($0.id) }) else { return }
        present(next)
        if alert { NSSound(named: "Glass")?.play() }
    }

    private func present(_ message: OutgoingMessage) {
        current?.close()
        let pending = queue.pending
        let position = (pending.firstIndex { $0.id == message.id } ?? 0) + 1
        let window = ApprovalWindow(
            message: message, position: position, total: pending.count,
            onSend: { [weak self] text in self?.approve(message.id, text: text) },
            onReject: { [weak self] reason in self?.reject(message.id, reason: reason) },
            onLater: { [weak self] in self?.later(message.id) })
        current = window
        window.show()
    }

    private func approve(_ id: String, text: String) {
        guard let message = queue.get(id), message.status == .pending else { return }
        current?.close()
        current = nil
        sending = true
        queue.update(id) {
            $0.status = .sending
            $0.finalText = text
            $0.edited = text != message.text
            $0.decidedAt = Date()
        }
        Task { @MainActor in
            do {
                try await WhatsAppSender.send(phone: message.phone, text: text)
                queue.update(id) { $0.status = .sent; $0.sentAt = Date() }
            } catch {
                queue.update(id) { $0.status = .failed; $0.error = error.localizedDescription }
                let alert = NSAlert()
                alert.messageText = "Não enviei a mensagem para \(message.contactName ?? message.phone)"
                alert.informativeText = error.localizedDescription
                NSApp.activate()
                alert.runModal()
            }
            sending = false
            showNextIfIdle()
        }
    }

    private func reject(_ id: String, reason: String?) {
        queue.update(id) {
            $0.status = .rejected
            $0.rejectReason = reason
            $0.decidedAt = Date()
        }
        current?.close()
        current = nil
        showNextIfIdle()
    }

    private func later(_ id: String) {
        snoozed.insert(id)
        current?.close()
        current = nil
        showNextIfIdle()
    }

    // MARK: - Menu

    private func refreshStatus() {
        let count = queue.pending.count
        statusItem.button?.title = count > 0 ? " \(count)" : ""
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let pending = queue.pending
        let header = NSMenuItem(title: pending.isEmpty ? "Nenhuma mensagem pendente" : "\(pending.count) para aprovar",
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for message in pending {
            let name = [message.contactName, message.company].compactMap { $0 }.joined(separator: " · ")
            let preview = message.text.replacingOccurrences(of: "\n", with: " ").prefix(40)
            let item = NSMenuItem(title: "\(name.isEmpty ? message.phone : name) — \(preview)",
                                  action: #selector(openPending(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = message.id
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let trusted = WhatsAppSender.isTrusted(prompt: false)
        let access = NSMenuItem(title: trusted ? "Acessibilidade: liberada" : "Acessibilidade: liberar…",
                                action: trusted ? nil : #selector(openAccessibility), keyEquivalent: "")
        access.target = self
        menu.addItem(access)

        let login = NSMenuItem(title: "Abrir ao iniciar sessão", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let port = NSMenuItem(title: "API em 127.0.0.1:\(Config.port)", action: nil, keyEquivalent: "")
        port.isEnabled = false
        menu.addItem(port)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Sair", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func openPending(_ sender: NSMenuItem) {
        guard !sending, let id = sender.representedObject as? String, let message = queue.get(id),
              message.status == .pending else { return }
        snoozed.remove(id)
        present(message)
    }

    @objc private func openAccessibility() {
        _ = WhatsAppSender.isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}
