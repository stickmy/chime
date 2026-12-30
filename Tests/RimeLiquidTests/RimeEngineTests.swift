import Foundation
import Testing
@testable import LiquidUI
@testable import RimeEngine

@Suite("RimeEngine Integration")
struct RimeEngineTests {
    @Test("Links against librime 1.19+ and reports version string")
    func reportsLibrimeVersion() {
        let version = RimeRuntime.shared.librimeVersion
        #expect(!version.isEmpty)
        #expect(version != "unknown")
        #expect(version.hasPrefix("1."))
    }

    @Test("Starts isolated librime session, toggles ascii_mode, and shuts down cleanly")
    func isolatedSessionLifecycle() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("rime-liquid-test-\(UUID().uuidString)", isDirectory: true)
        let sharedDir = tmp.appendingPathComponent("shared", isDirectory: true)
        let userDir = tmp.appendingPathComponent("user", isDirectory: true)
        let logDir = tmp.appendingPathComponent("logs", isDirectory: true)
        defer {
            RimeRuntime.shared.shutdown()
            try? FileManager.default.removeItem(at: tmp)
        }

        let config = RimeRuntimeConfig(sharedDataDir: sharedDir, userDataDir: userDir, logDir: logDir)
        RimeRuntime.shared.start(config: config, waitForMaintenance: true)

        let session = try #require(RimeRuntime.shared.createSession())
        let initialAscii = session.isAsciiMode
        session.setAsciiMode(!initialAscii)
        #expect(session.isAsciiMode == !initialAscii)
        let toggledBack = session.toggleAsciiMode()
        #expect(toggledBack == initialAscii)
        #expect(session.isAsciiMode == initialAscii)
        #expect(session.snapshot().isComposing == false)
    }

    @Test("LiquidAppearance encodes and decodes cleanly")
    func appearanceRoundTrip() throws {
        var custom = LiquidAppearance.default
        custom.glassStyle = .clear
        custom.tintPreset = .ocean
        custom.highlightStyle = .warmAmber
        custom.layoutMode = .verticalCard
        custom.fontSize = 18
        custom.showInlinePreedit = false

        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(LiquidAppearance.self, from: data)
        #expect(decoded == custom)
    }
}
