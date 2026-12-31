import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let controller = AppController()
    app.delegate = controller
    app.setActivationPolicy(.regular)
    // run() never returns, so the controller stays alive for the life of the app.
    withExtendedLifetime(controller) { app.run() }
}
