import AppKit

let app = NSApplication.shared

// `WABridge --preview <arquivo.png> [light|dark]` gera uma imagem do popup com dados de exemplo.
let arguments = CommandLine.arguments
if arguments.count >= 3, arguments[1] == "--preview" {
    app.setActivationPolicy(.prohibited)
    PreviewRenderer.render(to: arguments[2], dark: arguments.count > 3 && arguments[3] == "dark")
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
