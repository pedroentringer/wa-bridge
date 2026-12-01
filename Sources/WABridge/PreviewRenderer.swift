import AppKit

/// Renderiza o popup com dados de exemplo, para revisar o visual sem abrir o app.
enum PreviewRenderer {
    static func render(to path: String, dark: Bool) {
        let sample = OutgoingMessage(
            id: "preview", createdAt: Date(), leadId: 123, leadName: "Distribuidora Exemplo",
            company: "Distribuidora Exemplo Ltda", contactName: "Mariana Souza", phone: "5544999990000",
            text: "Oi, Mariana, tudo bem? Aqui é o Pedro, do Meu Rastreio.\nVi que vocês abriram o CD novo em Maringá e estão contratando motoristas. Como vocês estão organizando as rotas hoje?",
            context: "D0: primeiro contato. Pediu contato pelo site ontem. Distribuidora de alimentos, ~40 veículos próprios, CD novo em Maringá (notícia de 11/2026).",
            link: "https://odoo.meurastreio.app/odoo/crm/123", kind: "cadência", status: .pending, finalText: nil,
            edited: false, decidedAt: nil, sentAt: nil, error: nil, rejectReason: nil, acked: false)
        let window = ApprovalWindow(message: sample, position: 1, total: 3, onSend: { _ in }, onReject: { _ in }, onLater: {})
        window.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let view = window.window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
