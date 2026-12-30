import AppKit
import Foundation
import InputMethodKit
import RimeEngine

@MainActor
private func runApplication() {
    let args = CommandLine.arguments

    if args.contains("--install") {
        let bundleURL = Bundle.main.bundleURL
        let ok = InputSourceRegistrar.installAndEnable(bundleURL: bundleURL)
        exit(ok ? 0 : 1)
    }

    if args.contains("--register-only") {
        let bundleURL = Bundle.main.bundleURL
        let ok = InputSourceRegistrar.registerOnly(bundleURL: bundleURL)
        exit(ok ? 0 : 1)
    }

    if args.contains("--uninstall") {
        let ok = InputSourceRegistrar.disableAll()
        exit(ok ? 0 : 1)
    }

    if args.contains("--version") {
        print("RimeLiquid 0.1.0 (librime \(RimeRuntime.shared.librimeVersion))")
        exit(0)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String
        ?? "RimeLiquid_1_Connection"
    let bundleId = Bundle.main.bundleIdentifier ?? InputSourceRegistrar.bundleIdentifier

    guard let server = IMKServer(name: connectionName, bundleIdentifier: bundleId) else {
        fputs("[RimeLiquid] Failed to start IMKServer (\(connectionName) / \(bundleId))\n", stderr)
        exit(1)
    }

    IMECoordinator.shared.server = server
    IMECoordinator.shared.startRime()
    app.run()
}

runApplication()
