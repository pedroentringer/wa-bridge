import AppKit
import ApplicationServices

/// Leitura da árvore de acessibilidade do WhatsApp (só botões e campos de texto, sem conversas).
enum AXInspector {
    struct Node: Encodable {
        let role: String
        let subrole: String?
        let title: String?
        let description: String?
        let identifier: String?
        let help: String?
        let valueLength: Int?
        let focused: Bool
        let depth: Int
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        (attribute(element, name) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    static func whatsApp() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Config.whatsAppBundleId).first else { return nil }
        return AXUIElementCreateApplication(app.processIdentifier)
    }

    static func windows() -> [AXUIElement] {
        guard let app = whatsApp() else { return [] }
        return (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    }

    static func focusedWindow() -> AXUIElement? {
        guard let app = whatsApp() else { return nil }
        if let window = attribute(app, kAXFocusedWindowAttribute) { return (window as! AXUIElement) }
        return (attribute(app, kAXWindowsAttribute) as? [AXUIElement])?.first
    }

    static func walk(_ element: AXUIElement, depth: Int = 0, maxDepth: Int = 40, visit: (AXUIElement, Int) -> Bool) {
        guard depth <= maxDepth, visit(element, depth) else { return }
        for child in children(element) { walk(child, depth: depth + 1, maxDepth: maxDepth, visit: visit) }
    }

    /// Campos de texto e botões da barra de mensagem (sem lista de conversas nem nomes).
    static func dump() -> [Node] {
        guard let window = focusedWindow() else { return [] }
        var nodes: [Node] = []
        let interesting: Set<String> = ["AXButton", "AXTextArea", "AXTextField"]
        walk(window) { element, depth in
            let role = string(element, kAXRoleAttribute) ?? "?"
            let identifier = string(element, kAXIdentifierAttribute) ?? ""
            if interesting.contains(role) && (identifier.hasPrefix("ChatBar_") || role != "AXButton") {
                let value = attribute(element, kAXValueAttribute) as? String
                nodes.append(Node(role: role, subrole: string(element, kAXSubroleAttribute),
                                  title: nil,
                                  description: identifier.hasPrefix("ChatBar_") ? string(element, kAXDescriptionAttribute) : nil,
                                  identifier: string(element, kAXIdentifierAttribute),
                                  help: string(element, kAXHelpAttribute),
                                  valueLength: value?.count,
                                  focused: (attribute(element, kAXFocusedAttribute) as? Bool) ?? false,
                                  depth: depth))
            }
            return nodes.count < 400
        }
        return nodes
    }
}
