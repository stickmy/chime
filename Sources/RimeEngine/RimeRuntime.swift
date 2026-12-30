import CLibrime
import Darwin
import Foundation

/// Configuration for bootstrapping the process-wide `librime` runtime.
public struct RimeRuntimeConfig: Sendable {
    public let sharedDataDir: URL
    public let userDataDir: URL
    public let logDir: URL
    public let distributionName: String
    public let distributionCodeName: String
    public let distributionVersion: String

    public init(
        sharedDataDir: URL,
        userDataDir: URL,
        logDir: URL,
        distributionName: String = "清韵",
        distributionCodeName: String = "RimeLiquid",
        distributionVersion: String = "0.1.0"
    ) {
        self.sharedDataDir = sharedDataDir
        self.userDataDir = userDataDir
        self.logDir = logDir
        self.distributionName = distributionName
        self.distributionCodeName = distributionCodeName
        self.distributionVersion = distributionVersion
    }

    /// Standard macOS configuration reusing the user's existing `~/Library/Rime` directory.
    public static func standard(bundleSharedDataDir: URL? = nil) -> RimeRuntimeConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let userDir = home.appendingPathComponent("Library/Rime", isDirectory: true)
        let sharedDir: URL
        if let bundleDir = bundleSharedDataDir,
           FileManager.default.fileExists(atPath: bundleDir.path) {
            sharedDir = bundleDir
        } else {
            // Reuse user's Rime data dir as shared fallback when no bundled recipes exist
            sharedDir = userDir
        }
        let logDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("rime-liquid-logs", isDirectory: true)

        let distributionVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        return RimeRuntimeConfig(
            sharedDataDir: sharedDir,
            userDataDir: userDir,
            logDir: logDir,
            distributionVersion: distributionVersion
        )
    }
}

/// Process-wide singleton managing `librime` initialization, deployment, sync, and notifications.
public final class RimeRuntime: @unchecked Sendable {
    public static let shared = RimeRuntime()

    private let lock = NSLock()
    private var isSetupDone = false
    private var isStarted = false
    private var api: UnsafeMutablePointer<RimeApi>?
    private var config: RimeRuntimeConfig?
    private var notificationHandler: (@Sendable (RimeNotification) -> Void)?

    private init() {}

    /// Acquire the raw `RimeApi` pointer once started.
    internal var rawApi: UnsafeMutablePointer<RimeApi>? {
        lock.withLock { api }
    }

    /// Active Rime user data directory (`~/Library/Rime` by default).
    public var userDataDirectoryURL: URL {
        lock.withLock { config?.userDataDir ?? RimeRuntimeConfig.standard().userDataDir }
    }

    /// Active Rime log directory.
    public var logDirectoryURL: URL {
        lock.withLock { config?.logDir ?? RimeRuntimeConfig.standard().logDir }
    }

    /// Current librime semantic version string (e.g. "1.19.0").
    public var librimeVersion: String {
        guard let api = rime_get_api(), let cstr = api.pointee.get_version?() else {
            return "unknown"
        }
        return String(cString: cstr)
    }

    /// Whether librime is currently running a background deployment / maintenance pass.
    public var isMaintenanceMode: Bool {
        guard let rimeApi = rawApi else { return false }
        return rimeApi.pointee.is_maintenance_mode?() == True
    }

    /// Block until any in-flight librime maintenance/deployment thread finishes.
    public func waitForMaintenance() {
        guard let rimeApi = rawApi else { return }
        rimeApi.pointee.join_maintenance_thread?()
    }

    /// Start the librime engine. Safe to call multiple times; subsequent calls are no-ops.
    public func start(
        config: RimeRuntimeConfig = .standard(),
        waitForMaintenance: Bool = false,
        onNotification: (@Sendable (RimeNotification) -> Void)? = nil
    ) {
        lock.lock()

        if let onNotification {
            self.notificationHandler = onNotification
        }

        if isStarted {
            lock.unlock()
            if waitForMaintenance {
                self.waitForMaintenance()
            }
            return
        }

        guard let rimeApi = rime_get_api() else {
            lock.unlock()
            fputs("[RimeLiquid] Failed to acquire RimeApi pointer\n", stderr)
            return
        }

        let fm = FileManager.default
        try? fm.createDirectory(at: config.userDataDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: config.sharedDataDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: config.logDir, withIntermediateDirectories: true)

        self.api = rimeApi
        self.config = config

        let needsSetup = !isSetupDone
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        withTraits(for: config) { traits in
            if needsSetup {
                rimeApi.pointee.setup?(&traits)
                isSetupDone = true
            }
            rimeApi.pointee.set_notification_handler?(rimeNotificationTrampoline, selfPtr)
            rimeApi.pointee.initialize?(&traits)
        }

        // Start quick check so stale schemas deploy automatically without blocking boot
        _ = rimeApi.pointee.start_maintenance?(False)
        isStarted = true
        lock.unlock()

        if waitForMaintenance {
            rimeApi.pointee.join_maintenance_thread?()
        }
    }

    /// Trigger a full Rime deployment (rebuilds schemas & dictionaries from `~/Library/Rime`).
    public func deploy() {
        lock.lock()
        guard isStarted, let rimeApi = api, let config else {
            lock.unlock()
            return
        }
        lock.unlock()

        rimeApi.pointee.join_maintenance_thread?()
        rimeApi.pointee.finalize?()
        withTraits(for: config) { traits in
            rimeApi.pointee.initialize?(&traits)
        }
        _ = rimeApi.pointee.start_maintenance?(True)
    }

    /// Inspects `*.userdb/LOCK` files under `userDataDir` for an active POSIX `fcntl` lock held by another process
    /// (for example, a co-resident Squirrel instance sharing `~/Library/Rime`).
    /// Returns a human-readable process name when another process holds the lock, or `nil` if uncontested.
    public func conflictingUserDBLockHolder(in directory: URL? = nil) -> String? {
        let dir = directory ?? userDataDirectoryURL
        return Self.detectConflictingUserDBLockHolder(in: dir)
    }

    public static func detectConflictingUserDBLockHolder(in directory: URL) -> String? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let currentPID = getpid()
        for entry in entries where entry.pathExtension == "userdb" {
            let lockURL = entry.appendingPathComponent("LOCK")
            guard fm.fileExists(atPath: lockURL.path) else { continue }
            let fd = open(lockURL.path, O_RDONLY)
            guard fd >= 0 else { continue }
            defer { close(fd) }

            var lockInfo = flock()
            lockInfo.l_type = Int16(F_WRLCK)
            lockInfo.l_whence = Int16(SEEK_SET)
            lockInfo.l_start = 0
            lockInfo.l_len = 0

            if fcntl(fd, F_GETLK, &lockInfo) == 0,
               lockInfo.l_type != Int16(F_UNLCK),
               lockInfo.l_pid > 0,
               lockInfo.l_pid != currentPID {
                var buffer = [CChar](repeating: 0, count: 256)
                let len = proc_name(lockInfo.l_pid, &buffer, UInt32(buffer.count))
                let rawName: String
                if len > 0 {
                    let bytes = buffer.prefix(Int(len)).prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    rawName = String(decoding: bytes, as: UTF8.self)
                } else {
                    rawName = "其他 Rime 进程"
                }
                if rawName.caseInsensitiveCompare("Squirrel") == .orderedSame {
                    return "鼠须管"
                }
                return rawName.isEmpty ? "其他 Rime 进程" : rawName
            }
        }
        return nil
    }

    /// Trigger Rime user dictionary sync (`sync_user_data`).
    @discardableResult
    public func syncUserData() -> Bool {
        guard let rimeApi = rawApi else { return false }
        return rimeApi.pointee.sync_user_data?() == True
    }

    /// List all schemas configured in the current Rime deployment.
    public func availableSchemas() -> [SchemaInfo] {
        guard let rimeApi = rawApi else { return [] }
        var list = RimeSchemaList(size: 0, list: nil)
        guard rimeApi.pointee.get_schema_list?(&list) == True else { return [] }
        defer { rimeApi.pointee.free_schema_list?(&list) }

        guard let base = list.list, list.size > 0 else { return [] }
        var result: [SchemaInfo] = []
        result.reserveCapacity(list.size)
        for i in 0..<list.size {
            let item = base[i]
            let id = item.schema_id.map { String(cString: $0) } ?? ""
            let name = item.name.map { String(cString: $0) } ?? id
            if !id.isEmpty {
                result.append(SchemaInfo(id: id, name: name))
            }
        }
        return result
    }

    public func createSession() -> RimeSession? {
        guard let rimeApi = rawApi else { return nil }
        let sid = rimeApi.pointee.create_session?() ?? 0
        guard sid != 0 else { return nil }
        return RimeSession(api: rimeApi, sessionId: sid)
    }

    public func shutdown() {
        lock.lock()
        guard isStarted, let rimeApi = api else {
            lock.unlock()
            return
        }
        isStarted = false
        api = nil
        lock.unlock()

        rimeApi.pointee.join_maintenance_thread?()
        rimeApi.pointee.finalize?()
    }

    fileprivate func dispatchNotification(type: String, value: String) {
        let event: RimeNotification
        switch (type, value) {
        case ("deploy", "start"):
            event = .deployStarted
        case ("deploy", "success"):
            event = .deploySucceeded
        case ("deploy", "failure"):
            event = .deployFailed
        case ("schema", _):
            let parts = value.split(separator: "/", maxSplits: 1)
            let id = parts.first.map(String.init) ?? value
            let name = parts.count > 1 ? String(parts[1]) : id
            event = .schemaChanged(schemaId: id, schemaName: name)
        case ("option", _):
            if value.hasPrefix("!") {
                event = .optionChanged(option: String(value.dropFirst()), enabled: false)
            } else {
                event = .optionChanged(option: value, enabled: true)
            }
        default:
            event = .other(type: type, value: value)
        }

        let handler = lock.withLock { notificationHandler }
        handler?(event)
    }

    private func withTraits(for config: RimeRuntimeConfig, body: (inout RimeTraits) -> Void) {
        config.sharedDataDir.path.withCString { sharedPtr in
            config.userDataDir.path.withCString { userPtr in
                config.logDir.path.withCString { logPtr in
                    config.distributionName.withCString { distNamePtr in
                        config.distributionCodeName.withCString { distCodePtr in
                            config.distributionVersion.withCString { distVerPtr in
                                "rime.liquid".withCString { appNamePtr in
                                    var traits = rime_liquid_make_traits()
                                    traits.shared_data_dir = sharedPtr
                                    traits.user_data_dir = userPtr
                                    traits.log_dir = logPtr
                                    traits.distribution_name = distNamePtr
                                    traits.distribution_code_name = distCodePtr
                                    traits.distribution_version = distVerPtr
                                    traits.app_name = appNamePtr
                                    traits.min_log_level = 2 // WARNING/ERROR only
                                    body(&traits)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private func rimeNotificationTrampoline(
    contextObject: UnsafeMutableRawPointer?,
    sessionId: RimeSessionId,
    messageType: UnsafePointer<CChar>?,
    messageValue: UnsafePointer<CChar>?
) {
    guard let contextObject else { return }
    let runtime = Unmanaged<RimeRuntime>.fromOpaque(contextObject).takeUnretainedValue()
    let type = messageType.map { String(cString: $0) } ?? ""
    let value = messageValue.map { String(cString: $0) } ?? ""
    runtime.dispatchNotification(type: type, value: value)
}
