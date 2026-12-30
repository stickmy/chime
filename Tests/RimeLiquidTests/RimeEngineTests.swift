import Foundation
import Testing
@testable import LiquidUI
@testable import RimeEngine

@Suite("RimeEngine Integration", .serialized)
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

    @Test("Zero-setup bundled rime-ice shared data composes Chinese in an empty user directory")
    func zeroSetupBundledRimeIceColdStart() throws {
        // Locate Vendor/rime-ice relative to package root; skip gracefully if not fetched yet
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundledShared = packageRoot.appendingPathComponent("Vendor/rime-ice", isDirectory: true)
        guard FileManager.default.fileExists(atPath: bundledShared.appendingPathComponent("default.yaml").path) else {
            return
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("chime-coldstart-test-\(UUID().uuidString)", isDirectory: true)
        let emptyUserDir = tmp.appendingPathComponent("user", isDirectory: true)
        let logDir = tmp.appendingPathComponent("logs", isDirectory: true)
        defer {
            RimeRuntime.shared.shutdown()
            try? FileManager.default.removeItem(at: tmp)
        }

        let config = RimeRuntimeConfig(sharedDataDir: bundledShared, userDataDir: emptyUserDir, logDir: logDir)
        RimeRuntime.shared.start(config: config, waitForMaintenance: true)

        let session = try #require(RimeRuntime.shared.createSession())
        session.setAsciiMode(false)
        for ch in "nihao" {
            let key = RimeKeyEvent(keycode: Int32(ch.asciiValue!), modifiers: [])
            _ = session.processKey(key)
        }
        let snap = session.snapshot()
        #expect(snap.isComposing == true)
        let texts = snap.page?.candidates.map(\.text) ?? []
        #expect(texts.contains("你好"))
    }

    @Test("LiquidAppearance encodes, decodes, and ignores legacy glassStyle keys cleanly")
    func appearanceRoundTrip() throws {
        var custom = LiquidAppearance.default
        custom.tintPreset = .ocean
        custom.highlightStyle = .warmAmber
        custom.layoutMode = .verticalCard
        custom.fontSize = 18
        custom.showInlinePreedit = false

        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(LiquidAppearance.self, from: data)
        #expect(decoded == custom)

        // Legacy appearance.json with removed glassStyle field still decodes cleanly
        let legacyJSON = """
        {
          "animateHighlight": true,
          "candidateSpacing": 4,
          "fontSize": 15.5,
          "glassStyle": "clear",
          "highlightStyle": "systemAccent",
          "layoutMode": "horizontalCapsule",
          "showInlinePreedit": true,
          "showPagingIndicators": true,
          "tintPreset": "adaptive"
        }
        """
        let legacyDecoded = try JSONDecoder().decode(LiquidAppearance.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded.highlightStyle == .systemAccent)
        #expect(legacyDecoded.layoutMode == .horizontalCapsule)
        #expect(PanelColorScheme.light.resolvedNSAppearance()?.name == .aqua)
        #expect(PanelColorScheme.dark.resolvedNSAppearance()?.name == .darkAqua)
        #expect(PanelColorScheme.system.resolvedNSAppearance() != nil)
    }

    @Test("Detects conflicting userdb POSIX fcntl LOCK held by another process")
    func detectsConflictingUserDBLockHolder() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("chime-lock-test-\(UUID().uuidString)", isDirectory: true)
        let dbDir = tmp.appendingPathComponent("rime_ice.userdb", isDirectory: true)
        let lockFile = dbDir.appendingPathComponent("LOCK")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        try Data().write(to: lockFile)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Unlocked file -> nil
        #expect(RimeRuntime.detectConflictingUserDBLockHolder(in: tmp) == nil)

        // Spawn a short-lived Python child holding an exclusive POSIX fcntl lock (matching LevelDB)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [
            "-c",
            """
            import fcntl, sys, time
            f = open(sys.argv[1], 'r+')
            fcntl.lockf(f, fcntl.LOCK_EX)
            print('LOCKED', flush=True)
            time.sleep(5)
            """,
            lockFile.path,
        ]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        defer {
            if proc.isRunning { proc.terminate() }
            proc.waitUntilExit()
        }

        // Wait until child confirms lock acquisition
        let readyData = pipe.fileHandleForReading.readData(ofLength: 6)
        #expect(String(data: readyData, encoding: .utf8) == "LOCKED")

        let holder = RimeRuntime.detectConflictingUserDBLockHolder(in: tmp)
        #expect(holder != nil)
        #expect(!(holder?.isEmpty ?? true))
    }
}
