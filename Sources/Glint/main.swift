import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let arguments = CommandLine.arguments
    if arguments.count == 3, arguments[1] == "--render-preview" {
        Task { @MainActor in
            do {
                try await Preview.render(to: URL(fileURLWithPath: arguments[2]))
                exit(EXIT_SUCCESS)
            } catch {
                fputs("Glint: \(error.localizedDescription)\n", stderr)
                exit(EXIT_FAILURE)
            }
        }
        app.run()
        exit(EXIT_FAILURE)
    }
    if arguments.count == 3, arguments[1] == "--render-icon" {
        do {
            let url = URL(fileURLWithPath: arguments[2])
            try Preview.icon(at: url)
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
