import AppKit
import Carbon
import Foundation

/// Carbon Text Input Source (TIS) registration helper for `--install` CLI usage.
enum InputSourceRegistrar {
    static let bundleIdentifier = "com.shiki.inputmethod.RimeLiquid"

    static func installAndEnable(bundleURL: URL) -> Bool {
        let registerStatus = TISRegisterInputSource(bundleURL as CFURL)
        if registerStatus != noErr {
            fputs("[RimeLiquid] TISRegisterInputSource returned status \(registerStatus)\n", stderr)
        }

        // Query all input sources (including currently disabled ones) matching our bundle ID
        let filter: [String: Any] = [
            kTISPropertyBundleID as String: bundleIdentifier,
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource],
              !list.isEmpty else {
            fputs("[RimeLiquid] Input source not found in TIS registry for \(bundleIdentifier)\n", stderr)
            return false
        }

        var enabledAny = false
        for source in list {
            let status = TISEnableInputSource(source)
            if status == noErr {
                enabledAny = true
            }
        }
        return enabledAny
    }
}
