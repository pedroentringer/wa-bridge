import AppKit
import ApplicationServices

enum SendError: LocalizedError {
    case accessibility, notInstalled, notFrontmost(String), openFailed, composerNotFound, notSent, noWhatsApp(String)

    var errorDescription: String? {
        switch self {
        case .accessibility: "Sem permissão de Acessibilidade para o WA Bridge (Ajustes > Privacidade e Segurança > Acessibilidade)"
        case .notInstalled: "WhatsApp não encontrado"
        case let .notFrontmost(app): "O WhatsApp não ficou em primeiro plano (\(app)); nada foi enviado"
        case .openFailed: "Não consegui abrir a conversa no WhatsApp"
        case .composerNotFound: "Não achei a caixa de mensagem com o texto no WhatsApp (número sem WhatsApp?); nada foi enviado"
        case .notSent: "O texto ficou na caixa do WhatsApp sem sair; confira e envie à mão"
        case let .noWhatsApp(phone): "Número sem WhatsApp: \(phone)"
        }
    }
}

/// Abre a conversa com o texto pronto pelo link whatsapp://, confirma que o texto está na caixa de
/// mensagem, clica em enviar (ou Enter) e confere que a caixa esvaziou.
enum WhatsAppSender {
    static func isTrusted(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    @MainActor
    static func send(phone: String, text: String) async throws {
        guard isTrusted(prompt: true) else { throw SendError.accessibility }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.whatsAppBundleId) != nil else {
            throw SendError.notInstalled
        }
        let encoded = text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        guard let url = URL(string: "whatsapp://send?phone=\(phone)&text=\(encoded)"),
              NSWorkspace.shared.open(url) else { throw SendError.openFailed }

        try await Task.sleep(for: .seconds(2))
        NSRunningApplication.runningApplications(withBundleIdentifier: Config.whatsAppBundleId).first?.activate()

        // Espera a conversa abrir com o texto na caixa.
        var composer: AXUIElement?
        for _ in 0..<16 where composer == nil {
            try await Task.sleep(for: .milliseconds(500))
            composer = findComposer(containing: text)
        }
        guard let composer else {
            if dismissNotOnWhatsAppAlert() { throw SendError.noWhatsApp(phone) }
            throw SendError.composerNotFound
        }

        let front = NSWorkspace.shared.frontmostApplication
        guard front?.bundleIdentifier == Config.whatsAppBundleId else {
            throw SendError.notFrontmost(front?.localizedName ?? "nenhum")
        }
        AXUIElementSetAttributeValue(composer, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        try await Task.sleep(for: .milliseconds(300))

        if let button = findSendButton() {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        } else {
            pressReturn()
        }

        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(400))
            if findComposer(containing: text) == nil { return }
        }
        throw SendError.notSent
    }

    private static func pressReturn() {
        let source = CGEventSource(stateID: .hidSystemState)
        let returnKey: CGKeyCode = 36
        CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: source, virtualKey: returnKey, keyDown: false)?.post(tap: .cghidEventTap)
    }

    private static func normalized(_ value: String) -> String {
        value.replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Campo de texto da janela do WhatsApp que já contém o começo da mensagem.
    static func findComposer(containing text: String) -> AXUIElement? {
        guard let window = AXInspector.focusedWindow() else { return nil }
        let needle = String(normalized(text).prefix(40))
        var found: AXUIElement?
        AXInspector.walk(window) { element, _ in
            guard found == nil else { return false }
            let role = AXInspector.string(element, kAXRoleAttribute)
            if role == "AXTextArea" || role == "AXTextField",
               AXInspector.string(element, kAXIdentifierAttribute) == "ChatBar_ComposerTextView" || role == "AXTextArea",
               let value = AXInspector.attribute(element, kAXValueAttribute) as? String,
               normalized(value).contains(needle) {
                found = element
                return false
            }
            return true
        }
        return found
    }

    /// Fecha o aviso "O número de telefone ... não está no WhatsApp" e diz se ele apareceu.
    static func dismissNotOnWhatsAppAlert() -> Bool {
        let markers = ["não está no whatsapp", "isn't on whatsapp", "is not on whatsapp", "not on whatsapp"]
        for window in AXInspector.windows() {
            var hasAlert = false
            var okButton: AXUIElement?
            AXInspector.walk(window) { element, _ in
                let texts = [kAXValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute]
                    .compactMap { AXInspector.attribute(element, $0) as? String }
                    .map { $0.lowercased() }
                if texts.contains(where: { text in markers.contains { text.contains($0) } }) { hasAlert = true }
                if AXInspector.string(element, kAXRoleAttribute) == "AXButton",
                   texts.contains(where: { $0.trimmingCharacters(in: .whitespaces) == "ok" }) { okButton = element }
                return true
            }
            if hasAlert {
                if let okButton { AXUIElementPerformAction(okButton, kAXPressAction as CFString) }
                return true
            }
        }
        return false
    }

    /// Botão de enviar da conversa ("Enviar"/"Send").
    static func findSendButton() -> AXUIElement? {
        guard let window = AXInspector.focusedWindow() else { return nil }
        var found: AXUIElement?
        AXInspector.walk(window) { element, _ in
            guard found == nil else { return false }
            guard AXInspector.string(element, kAXRoleAttribute) == "AXButton" else { return true }
            let labels = [kAXDescriptionAttribute, kAXTitleAttribute, kAXIdentifierAttribute, kAXHelpAttribute]
                .compactMap { AXInspector.string(element, $0)?.lowercased() }
            let cleaned = labels.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\u{200E}\u{200F}").union(.whitespaces)) }
            if cleaned.contains(where: { $0 == "chatbar_sendbutton" || $0 == "enviar" || $0 == "send" || $0.hasPrefix("enviar mensagem") || $0.hasPrefix("send message") }) {
                found = element
                return false
            }
            return true
        }
        return found
    }
}
