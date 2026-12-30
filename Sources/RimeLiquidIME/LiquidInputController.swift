import AppKit
import InputMethodKit
import LiquidUI
import RimeEngine

/// Process-wide coordinator owning the shared Liquid Glass panels, appearance config, and Rime runtime.
@MainActor
final class IMECoordinator {
    static let shared = IMECoordinator()

    var appearance: LiquidAppearance
    var server: IMKServer?
    let candidatePanel: CandidatePanelController
    let statusBadge: StatusBadgeController
    weak var activeController: LiquidInputController?
    private var lastKnownCaretRect: CGRect = CGRect(x: 400, y: 400, width: 2, height: 20)

    private init() {
        let loaded = LiquidAppearance.load()
        self.appearance = loaded
        self.candidatePanel = CandidatePanelController(appearance: loaded)
        self.statusBadge = StatusBadgeController(appearance: loaded)

        DistributedNotificationCenter.default().addObserver(
            forName: LiquidAppearanceSync.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadAppearance()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: LiquidAppearanceSync.checkForUpdatesNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                UpdateController.shared.checkForUpdates()
            }
        }

        // LSBackgroundOnly IME processes can miss dynamic NSApp.effectiveAppearance updates;
        // explicitly track macOS system Light <-> Dark transitions so text & glass polarity always match.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncSystemAppearance()
            }
        }
    }

    func startRime() {
        let sharedDir = Bundle.main.resourceURL?.appendingPathComponent("RimeShared", isDirectory: true)
        let config = RimeRuntimeConfig.standard(bundleSharedDataDir: sharedDir)
        RimeRuntime.shared.start(config: config) { notification in
            Task { @MainActor in
                IMECoordinator.shared.handleRimeNotification(notification)
            }
        }
    }

    func startUpdater() {
        UpdateController.shared.startIfConfigured()
    }

    func reloadAppearance() {
        let updated = LiquidAppearance.load()
        appearance = updated
        candidatePanel.appearance = updated
        statusBadge.appearance = updated
        syncSystemAppearance()
    }

    func syncSystemAppearance() {
        candidatePanel.syncSystemAppearance()
        statusBadge.syncSystemAppearance()
    }

    func rememberCaretRect(_ rect: CGRect) {
        if rect.origin.x.isFinite && rect.origin.y.isFinite && (rect.origin.x != 0 || rect.origin.y != 0) {
            lastKnownCaretRect = rect
        }
    }

    func fallbackCaretRect() -> CGRect {
        let mouse = NSEvent.mouseLocation
        if mouse.x.isFinite && mouse.y.isFinite {
            return CGRect(x: mouse.x, y: mouse.y - 24, width: 2, height: 20)
        }
        return lastKnownCaretRect
    }

    func handleRimeNotification(_ notification: RimeNotification) {
        switch notification {
        case .deployStarted:
            statusBadge.show(message: "正在部署…", near: lastKnownCaretRect, duration: 1.5)
        case .deploySucceeded:
            statusBadge.show(message: "部署完成", near: lastKnownCaretRect, duration: 1.0)
        case .deployFailed:
            if let holder = RimeRuntime.shared.conflictingUserDBLockHolder() {
                statusBadge.show(message: "词库被\(holder)占用", near: lastKnownCaretRect, duration: 2.4)
            } else {
                statusBadge.show(message: "部署失败", near: lastKnownCaretRect, duration: 1.6)
            }
        case .schemaChanged(_, let name):
            if !name.isEmpty {
                statusBadge.show(message: name, near: lastKnownCaretRect, duration: 1.0)
            }
        case .optionChanged(let option, let enabled):
            if option == "ascii_mode" {
                statusBadge.show(message: enabled ? "A" : "中", near: lastKnownCaretRect, duration: 0.85)
            }
        case .other:
            break
        }
    }
}

/// Core macOS `InputMethodKit` controller bridging host apps, `RimeEngine`, and `LiquidUI`.
@MainActor
@objc(RimeLiquidInputController)
final class LiquidInputController: IMKInputController, CandidatePanelInteractionDelegate {
    private var session: RimeSession?
    private weak var currentClient: AnyObject?
    private var hasMarkedText = false
    private var lastAsciiMode: Bool?

    // Tracks a clean Shift tap (down -> up with no intervening non-modifier key)
    private var pendingShiftTapKeyCode: UInt16?
    private var lastModifierFlags: NSEvent.ModifierFlags = []

    nonisolated override init!(server: IMKServer!, delegate: Any!, client inputClient: Any!) {
        super.init(server: server, delegate: delegate, client: inputClient)
        nonisolated(unsafe) let clientRef = inputClient
        MainActor.assumeIsolated {
            self.currentClient = clientRef as AnyObject?
            self.session = RimeRuntime.shared.createSession()
            self.lastAsciiMode = self.session?.isAsciiMode
        }
    }

    // MARK: - Lifecycle

    nonisolated override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        nonisolated(unsafe) let controller = self
        nonisolated(unsafe) let senderRef = sender
        MainActor.assumeIsolated {
            controller.handleActivate(sender: senderRef)
        }
    }

    private func handleActivate(sender: Any?) {
        currentClient = sender as AnyObject?
        let coordinator = IMECoordinator.shared
        coordinator.activeController = self
        coordinator.candidatePanel.interactionDelegate = self
        if session == nil {
            session = RimeRuntime.shared.createSession()
        } else {
            session?.ensureAlive()
        }
        lastAsciiMode = session?.isAsciiMode
    }

    nonisolated override func deactivateServer(_ sender: Any!) {
        nonisolated(unsafe) let controller = self
        nonisolated(unsafe) let senderRef = sender
        MainActor.assumeIsolated {
            controller.handleDeactivate(sender: senderRef)
        }
        super.deactivateServer(sender)
    }

    private func handleDeactivate(sender: Any?) {
        performCommitComposition(sender: sender)
        IMECoordinator.shared.candidatePanel.hide(immediate: true)
        if IMECoordinator.shared.activeController === self {
            IMECoordinator.shared.activeController = nil
        }
    }

    nonisolated override func commitComposition(_ sender: Any!) {
        nonisolated(unsafe) let controller = self
        nonisolated(unsafe) let senderRef = sender
        MainActor.assumeIsolated {
            controller.performCommitComposition(sender: senderRef)
        }
    }

    private func performCommitComposition(sender: Any?) {
        guard let session else { return }
        if let committed = session.commitComposition(), !committed.isEmpty {
            insertCommittedText(committed, client: sender ?? currentClient)
        }
        clearMarkedTextIfNeeded(client: sender ?? currentClient)
        IMECoordinator.shared.candidatePanel.hide()
    }

    nonisolated override func recognizedEvents(_ sender: Any!) -> Int {
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged]
        return Int(mask.rawValue)
    }

    // MARK: - Event Handling

    nonisolated override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        nonisolated(unsafe) let controller = self
        nonisolated(unsafe) let eventRef = event
        nonisolated(unsafe) let senderRef = sender
        return MainActor.assumeIsolated {
            controller.processInputEvent(eventRef, client: senderRef)
        }
    }

    private func processInputEvent(_ event: NSEvent?, client sender: Any?) -> Bool {
        guard let event else { return false }
        currentClient = sender as AnyObject?

        if session == nil {
            session = RimeRuntime.shared.createSession()
        }
        guard let session else { return false }

        switch event.type {
        case .flagsChanged:
            return handleFlagsChanged(event, session: session, client: sender)
        case .keyDown:
            pendingShiftTapKeyCode = nil
            return handleKeyDown(event, session: session, client: sender)
        default:
            return false
        }
    }

    private func handleFlagsChanged(_ event: NSEvent, session: RimeSession, client: Any?) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let changed = flags.symmetricDifference(lastModifierFlags)
        defer { lastModifierFlags = flags }

        // Detect clean Shift press/release for toggling Chinese/English via Rime's ascii_composer
        if changed == .shift {
            if flags == .shift {
                pendingShiftTapKeyCode = event.keyCode
            } else if flags.isEmpty, let pressedCode = pendingShiftTapKeyCode {
                pendingShiftTapKeyCode = nil
                guard let keysym = KeyCodeMapper.mapModifierKeyCode(pressedCode) else { return false }

                let wasAscii = session.isAsciiMode
                // Feed press + release pair so Rime's ascii_composer handles inline_ascii / commit_code cleanly
                _ = session.processKey(RimeKeyEvent(keycode: keysym, modifiers: [.shift]))
                let releaseResult = session.processKey(RimeKeyEvent(keycode: keysym, modifiers: [.release]))
                applyProcessResult(releaseResult, client: client)

                // If user's Rime schema didn't toggle on Shift release, keep badge consistent with actual state
                let nowAscii = session.isAsciiMode
                if nowAscii != wasAscii {
                    lastAsciiMode = nowAscii
                    let caret = queryCaretRect(client: client)
                    IMECoordinator.shared.statusBadge.show(message: nowAscii ? "A" : "中", near: caret, duration: 0.85)
                }
            } else {
                pendingShiftTapKeyCode = nil
            }
        } else if !flags.isEmpty {
            pendingShiftTapKeyCode = nil
        }

        return false
    }

    private func handleKeyDown(_ event: NSEvent, session: RimeSession, client: Any?) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Control + Option + ` triggers Rime redeploy (matching Squirrel's ⌃⌥` shortcut)
        if mods == [.control, .option],
           event.keyCode == 50 || event.charactersIgnoringModifiers == "`" {
            RimeRuntime.shared.deploy()
            return true
        }

        // Never intercept Command shortcuts (Cmd+C, Cmd+V, Cmd+K, etc.)
        if mods.contains(.command) {
            return false
        }

        guard let rimeKey = KeyCodeMapper.mapKey(
            macKeyCode: event.keyCode,
            characters: event.characters,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            macModifierFlags: mods.rawValue,
            isRelease: false
        ) else {
            return false
        }

        let wasComposing = hasMarkedText || session.snapshot().isComposing
        let result = session.processKey(rimeKey)

        // First-idle-Return / idle control-key guard (avoids breaking WeChat screenshot & modal dialogs)
        if !result.handled && !wasComposing && result.committedText == nil && !result.snapshot.isComposing {
            return false
        }

        applyProcessResult(result, client: client)
        return result.handled
    }

    private func applyProcessResult(_ result: KeyProcessResult, client: Any?) {
        if let committed = result.committedText, !committed.isEmpty {
            insertCommittedText(committed, client: client)
        }

        let coordinator = IMECoordinator.shared

        if result.snapshot.isComposing {
            // Re-assert delegate ownership on every composing frame so IMK controller transitions
            // across fields can never leave the shared floating panel pointing at a stale delegate.
            coordinator.activeController = self
            coordinator.candidatePanel.interactionDelegate = self

            if coordinator.appearance.showInlinePreedit, let preedit = result.snapshot.preedit {
                updateMarkedText(preedit, client: client)
            } else {
                clearMarkedTextIfNeeded(client: client)
            }
            let caret = queryCaretRect(client: client)
            coordinator.candidatePanel.show(snapshot: result.snapshot, at: caret)
        } else {
            clearMarkedTextIfNeeded(client: client)
            coordinator.candidatePanel.hide()
        }

        if let status = result.status, let prev = lastAsciiMode, prev != status.isAsciiMode {
            lastAsciiMode = status.isAsciiMode
            let caret = queryCaretRect(client: client)
            coordinator.statusBadge.show(message: status.shortModeBadge, near: caret, duration: 0.85)
        } else if let status = result.status {
            lastAsciiMode = status.isAsciiMode
        }
    }

    // MARK: - CandidatePanelInteractionDelegate

    func candidatePanelDidSelect(index: Int) {
        guard let session else { return }
        let result = session.selectCandidate(onCurrentPage: index)
        applyProcessResult(result, client: currentClient)
    }

    func candidatePanelDidHover(index: Int) {
        // Hover shows its own subtle hover pill without hijacking keyboard highlight unless clicked
    }

    func candidatePanelDidRequestPageChange(backward: Bool) {
        guard let session else { return }
        let prevPage = session.snapshot().page?.pageNumber
        let result = session.changePage(backward: backward)
        if result.handled || result.snapshot.page?.pageNumber != prevPage {
            applyProcessResult(result, client: currentClient)
        }
    }

    // MARK: - Host Text Client Helpers

    private func insertCommittedText(_ text: String, client: Any?) {
        guard let textInput = client as? IMKTextInput else { return }
        textInput.insertText(text, replacementRange: NSRange(location: NSNotFound, length: NSNotFound))
        hasMarkedText = false
    }

    private func updateMarkedText(_ preedit: Preedit, client: Any?) {
        guard let textInput = client as? IMKTextInput else { return }
        let attributed = NSMutableAttributedString(
            string: preedit.text,
            attributes: [
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
        )
        let caretLoc = min(preedit.caretCharacterOffset, (preedit.text as NSString).length)
        textInput.setMarkedText(
            attributed,
            selectionRange: NSRange(location: caretLoc, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: NSNotFound)
        )
        hasMarkedText = true
    }

    private func clearMarkedTextIfNeeded(client: Any?) {
        guard hasMarkedText, let textInput = client as? IMKTextInput else { return }
        textInput.setMarkedText(
            "",
            selectionRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: NSNotFound)
        )
        hasMarkedText = false
    }

    private func queryCaretRect(client: Any?) -> CGRect {
        let coordinator = IMECoordinator.shared
        guard let textInput = client as? IMKTextInput else {
            return coordinator.fallbackCaretRect()
        }

        var lineRect = NSRect.zero
        _ = textInput.attributes(forCharacterIndex: 0, lineHeightRectangle: &lineRect)

        // Guard against Electron / Terminal / Spotlight returning degenerate zero rects
        if lineRect.origin.x.isFinite,
           lineRect.origin.y.isFinite,
           (lineRect.origin.x != 0 || lineRect.origin.y != 0) {
            if lineRect.height < 4 {
                lineRect.size.height = 20
            }
            coordinator.rememberCaretRect(lineRect)
            return lineRect
        }

        return coordinator.fallbackCaretRect()
    }

    // MARK: - Input Source Menu

    nonisolated override func menu() -> NSMenu! {
        nonisolated(unsafe) let controller = self
        nonisolated(unsafe) var result: NSMenu!
        MainActor.assumeIsolated {
            result = controller.buildInputMenu()
        }
        return result
    }

    private func buildInputMenu() -> NSMenu {
        let menu = NSMenu(title: "清韵")

        let deployItem = NSMenuItem(title: "重新部署", action: #selector(menuDeploy(_:)), keyEquivalent: "`")
        deployItem.keyEquivalentModifierMask = [.control, .option]
        deployItem.target = self
        menu.addItem(deployItem)

        let syncItem = NSMenuItem(title: "同步用户数据", action: #selector(menuSync(_:)), keyEquivalent: "")
        syncItem.target = self
        menu.addItem(syncItem)

        let logsItem = NSMenuItem(title: "日志…", action: #selector(menuOpenLogs(_:)), keyEquivalent: "")
        logsItem.target = self
        menu.addItem(logsItem)

        let userConfigItem = NSMenuItem(title: "用户设定…", action: #selector(menuOpenRimeDir(_:)), keyEquivalent: "")
        userConfigItem.target = self
        menu.addItem(userConfigItem)

        let appearanceItem = NSMenuItem(title: "外观设置…", action: #selector(menuOpenAppearance(_:)), keyEquivalent: "")
        appearanceItem.target = self
        menu.addItem(appearanceItem)

        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(menuCheckForUpdates(_:)), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let customPhraseItem = NSMenuItem(title: "编辑自定义短语…", action: #selector(menuEditCustomPhrase(_:)), keyEquivalent: "")
        customPhraseItem.target = self
        menu.addItem(customPhraseItem)

        return menu
    }

    @objc private func menuDeploy(_ sender: Any?) {
        RimeRuntime.shared.deploy()
    }

    @objc private func menuSync(_ sender: Any?) {
        let ok = RimeRuntime.shared.syncUserData()
        let coordinator = IMECoordinator.shared
        coordinator.statusBadge.show(
            message: ok ? "同步完成" : "同步失败",
            near: coordinator.fallbackCaretRect(),
            duration: 1.2
        )
    }

    @objc private func menuOpenLogs(_ sender: Any?) {
        let dir = RimeRuntime.shared.logDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func menuOpenRimeDir(_ sender: Any?) {
        let dir = RimeRuntime.shared.userDataDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func menuEditCustomPhrase(_ sender: Any?) {
        let dir = RimeRuntime.shared.userDataDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("custom_phrase.txt")
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let template = """
            # Rime table
            # coding: utf-8
            #@/db_name  custom_phrase.txt
            #@/db_type  tabledb
            #
            # 格式：词条<Tab>编码<Tab>权重（可选）
            """
            try? template.write(to: fileURL, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(fileURL)
    }

    @objc private func menuCheckForUpdates(_ sender: Any?) {
        UpdateController.shared.checkForUpdates(sender)
    }

    @objc private func menuOpenAppearance(_ sender: Any?) {
        // Launch nested Preferences helper app (own bundle ID so it never hijacks the IME's LaunchServices slot)
        let helperAppURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/RimeLiquidPreferences.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: helperAppURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: helperAppURL, configuration: config)
        } else {
            let url = LiquidAppearance.configFileURL
            if !FileManager.default.fileExists(atPath: url.path) {
                try? LiquidAppearance.default.save()
            }
            NSWorkspace.shared.open(url)
        }
    }
}
