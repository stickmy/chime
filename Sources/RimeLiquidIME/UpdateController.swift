import AppKit
import Foundation
import Sparkle

/// Owns Sparkle 2 automatic update checking and guided `.pkg` installation for the IME bundle.
///
/// Designed for `LSUIElement` / `InputMethodKit` processes:
/// - Skips starting Sparkle cleanly when `SUPublicEDKey` / `SUFeedURL` are unset (local dev builds).
/// - Suppresses Sparkle's initial permission prompt so typing is never interrupted unexpectedly.
/// - Explicitly activates the IME process only when presenting user-initiated update UI or alerts,
///   ensuring Sparkle dialogs never hide behind the active host window.
@MainActor
final class UpdateController: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    static let shared = UpdateController()

    private static let releasesFallbackURL = URL(string: "https://github.com/stickmy/chime/releases")!

    private var updaterController: SPUStandardUpdaterController?

    private override init() {
        super.init()
    }

    /// True when the bundle carries both a valid HTTPS `SUFeedURL` and a non-empty EdDSA `SUPublicEDKey`.
    var isConfigured: Bool {
        guard let info = Bundle.main.infoDictionary,
              let feedString = info["SUFeedURL"] as? String,
              let feedURL = URL(string: feedString),
              feedURL.scheme?.lowercased() == "https",
              let pubKey = info["SUPublicEDKey"] as? String else {
            return false
        }
        let trimmedKey = pubKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, Data(base64Encoded: trimmedKey) != nil else {
            return false
        }
        return true
    }

    /// Bootstraps Sparkle's background update scheduler when the bundle is release-configured.
    func startIfConfigured() {
        guard updaterController == nil, isConfigured else { return }
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: self
        )
    }

    /// User-initiated update check from the input source menu or Preferences helper.
    func checkForUpdates(_ sender: Any? = nil) {
        if updaterController == nil, isConfigured {
            startIfConfigured()
        }

        guard let controller = updaterController else {
            presentUnconfiguredAlert()
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(sender)
    }

    // MARK: - SPUUpdaterDelegate

    nonisolated func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool {
        false
    }

    // MARK: - SPUStandardUserDriverDelegate

    nonisolated func standardUserDriverWillShowModalAlert() {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard handleShowingUpdate, state.userInitiated else { return }
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Fallback Alert

    private func presentUnconfiguredAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "当前为本地开发构建"
        alert.informativeText = "此构建未配置 Sparkle EdDSA 更新公钥，无法直接校验自动更新。你可以前往 GitHub Releases 获取正式签名版本。"
        alert.addButton(withTitle: "打开 Releases")
        alert.addButton(withTitle: "好")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(Self.releasesFallbackURL)
        }
    }
}
