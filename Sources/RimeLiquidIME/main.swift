import AppKit
import Foundation
import InputMethodKit
import RimeEngine

@MainActor
private func runApplication() {
    let args = CommandLine.arguments

    if args.contains("--install") {
        _ = NSApplication.shared
        let bundleURL = Bundle.main.bundleURL
        let ok = InputSourceRegistrar.installAndEnable(bundleURL: bundleURL)
        exit(ok ? 0 : 1)
    }

    if args.contains("--register-only") {
        _ = NSApplication.shared
        let bundleURL = Bundle.main.bundleURL
        let ok = InputSourceRegistrar.registerOnly(bundleURL: bundleURL)
        exit(ok ? 0 : 1)
    }

    if args.contains("--is-enabled") {
        _ = NSApplication.shared
        exit(InputSourceRegistrar.isEnabledInUserList() ? 0 : 1)
    }

    if args.contains("--uninstall") {
        _ = NSApplication.shared
        let ok = InputSourceRegistrar.disableAll()
        exit(ok ? 0 : 1)
    }

    if args.contains("--version") {
        let ver = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        print("Chime (清韵) \(ver) (librime \(RimeRuntime.shared.librimeVersion))")
        exit(0)
    }

    // Never fall through into the long-running IMKServer loop if invoked with an unknown --flag
    if let unknownFlag = args.dropFirst().first(where: { $0.hasPrefix("--") }) {
        fputs("[Chime] Unknown option: \(unknownFlag)\n", stderr)
        exit(2)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String
        ?? "Chime_1_Connection"
    let bundleId = Bundle.main.bundleIdentifier ?? InputSourceRegistrar.bundleIdentifier

    guard let server = IMKServer(name: connectionName, bundleIdentifier: bundleId) else {
        fputs("[RimeLiquid] Failed to start IMKServer (\(connectionName) / \(bundleId))\n", stderr)
        exit(1)
    }

    IMECoordinator.shared.server = server
    IMECoordinator.shared.startRime()
    IMECoordinator.shared.startUpdater()
    app.run()
}

runApplication()
