import AppKit
import SwiftUI

/// Estado editável do popup.
final class ApprovalModel: ObservableObject {
    let message: OutgoingMessage
    let position: Int
    let total: Int
    @Published var text: String
    @Published var rejecting = false
    @Published var reason = ""

    init(message: OutgoingMessage, position: Int, total: Int) {
        self.message = message
        self.position = position
        self.total = total
        self.text = message.text
    }

    var edited: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines) != message.text }
}

struct ApprovalView: View {
    @ObservedObject var model: ApprovalModel
    let onSend: (String) -> Void
    let onReject: (String?) -> Void
    let onLater: () -> Void
    @FocusState private var editorFocused: Bool

    private var message: OutgoingMessage { model.message }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let context = message.context, !context.isEmpty { contextBox(context) }
            editor
            if model.rejecting { rejectBox } else { actions }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .padding(.top, 28)
        .frame(minWidth: 440, idealWidth: 500, minHeight: 440)
        .onAppear { editorFocused = true }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(initials)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.accentColor.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(message.contactName ?? message.leadName ?? "Contato")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                if let company = message.company {
                    Text(company)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Label(ApprovalWindow.formatPhone(message.phone), systemImage: "phone")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    if let kind = message.kind { chip(kind) }
                    if model.total > 1 { chip("\(model.position) de \(model.total)") }
                }
                if let link = message.link, let url = URL(string: link) {
                    Link(destination: url) {
                        Label(message.leadId.map { "Lead #\($0)" } ?? "Abrir lead", systemImage: "arrow.up.right.square")
                            .font(.system(size: 12))
                    }
                }
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.secondary.opacity(0.15)))
            .foregroundStyle(.secondary)
    }

    private func contextBox(_ context: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Contexto", systemImage: "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(context)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .help(context)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Mensagem")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if model.edited {
                    Text("editada")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                Spacer()
                Text("\(model.text.count) caracteres")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            TextEditor(text: $model.text)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .padding(10)
                .focused($editorFocused)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(editorFocused ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25)))
                .frame(minHeight: 150)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button(role: .destructive) { model.rejecting = true } label: { Text("Recusar") }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            Spacer()
            Button("Depois", action: onLater)
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Button {
                let text = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { NSSound.beep() } else { onSend(text) }
            } label: {
                Label("Enviar", systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .help("⌘↩")
        }
    }

    private var rejectBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Motivo (opcional, volta para o agente)", text: $model.reason)
                .textFieldStyle(.roundedBorder)
                .onSubmit(confirmReject)
            HStack {
                Spacer()
                Button("Voltar") { model.rejecting = false }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button("Recusar mensagem", role: .destructive, action: confirmReject)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
            }
        }
    }

    private func confirmReject() {
        let reason = model.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        onReject(reason.isEmpty ? nil : reason)
    }

    private var initials: String {
        let name = message.contactName ?? message.leadName ?? "?"
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// Janela que hospeda o popup.
final class ApprovalWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let messageId: String
    private var decided = false
    private let onLater: () -> Void

    init(message: OutgoingMessage, position: Int, total: Int,
         onSend: @escaping (String) -> Void, onReject: @escaping (String?) -> Void, onLater: @escaping () -> Void) {
        messageId = message.id
        self.onLater = onLater
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 520),
                          styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        let model = ApprovalModel(message: message, position: position, total: total)
        let view = ApprovalView(
            model: model,
            onSend: { [weak self] text in self?.decided = true; onSend(text) },
            onReject: { [weak self] reason in self?.decided = true; onReject(reason) },
            onLater: { [weak self] in self?.decided = true; onLater() })
        window.contentView = NSHostingView(rootView: view)
        window.title = "Enviar WhatsApp"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

    func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        decided = true
        window.orderOut(nil)
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        if !decided {
            decided = true
            onLater()
        }
    }

    static func formatPhone(_ digits: String) -> String {
        guard digits.hasPrefix("55"), digits.count >= 12 else { return "+\(digits)" }
        let area = digits.dropFirst(2).prefix(2)
        let local = digits.dropFirst(4)
        return "+55 (\(area)) \(local.prefix(local.count - 4))-\(local.suffix(4))"
    }
}
