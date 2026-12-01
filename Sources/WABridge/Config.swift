import Foundation
import Security

enum Config {
    static let port: UInt16 = 47823
    static let whatsAppBundleId = "net.whatsapp.WhatsApp"
    static let maxTextLength = 4000

    static let configDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/meu-rastreio", isDirectory: true)
    /// Arquivo lido pelos scripts (`WA_BRIDGE_URL`, `WA_BRIDGE_TOKEN`).
    static let envFile = configDir.appendingPathComponent("wa-bridge.env")

    static let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WABridge", isDirectory: true)
    static let queueFile = supportDir.appendingPathComponent("queue.json")

    /// Lê o token do arquivo de configuração ou cria um novo na primeira execução.
    static func loadOrCreateToken() -> String {
        let prefix = "WA_BRIDGE_TOKEN="
        if let content = try? String(contentsOf: envFile, encoding: .utf8),
           let line = content.split(separator: "\n").first(where: { $0.hasPrefix(prefix) }) {
            return String(line.dropFirst(prefix.count))
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        try? FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        let body = "WA_BRIDGE_URL=http://127.0.0.1:\(port)\nWA_BRIDGE_TOKEN=\(token)\n"
        FileManager.default.createFile(atPath: envFile.path, contents: Data(body.utf8),
                                       attributes: [.posixPermissions: 0o600])
        return token
    }
}
