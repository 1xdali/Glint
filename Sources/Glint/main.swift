import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let arguments = CommandLine.arguments
    if arguments.count == 3, ["--render-preview", "--render-icon"].contains(arguments[1]) {
        do {
            let url = URL(fileURLWithPath: arguments[2])
            if arguments[1] == "--render-preview" { try Preview.render(to: url) }
            else { try Preview.icon(at: url) }
            exit(EXIT_SUCCESS)
        } catch {
            fputs("Glint: \(error.localizedDescription)\n", stderr)
            exit(EXIT_FAILURE)
        }
    }
    let delegate = GlintApp()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
