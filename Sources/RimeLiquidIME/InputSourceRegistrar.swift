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

        // Enable parent input method container(s) FIRST, then selectable input mode(s),
        // because TIS requires the parent container enabled before child modes become selectable.
        let ordered = list.sorted { lhs, rhs in
            let lIsMode = isInputMode(lhs)
            let rIsMode = isInputMode(rhs)
            return !lIsMode && rIsMode
        }

        var enabledAny = false
        for source in ordered {
            let status = TISEnableInputSource(source)
            if status == noErr {
                enabledAny = true
            }
        }
        return enabledAny
    }

    static func registerOnly(bundleURL: URL) -> Bool {
        let registerStatus = TISRegisterInputSource(bundleURL as CFURL)
        if registerStatus != noErr {
            fputs("[RimeLiquid] TISRegisterInputSource returned status \(registerStatus)\n", stderr)
            return false
        }
        return true
    }

    static func disableAll() -> Bool {
        let filter: [String: Any] = [
            kTISPropertyBundleID as String: bundleIdentifier,
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource] else {
            return true
        }
        // Disable child input mode(s) FIRST, then parent container(s).
        let ordered = list.sorted { lhs, rhs in
            isInputMode(lhs) && !isInputMode(rhs)
        }
        var ok = true
        for source in ordered {
            let status = TISDisableInputSource(source)
            if status != noErr {
                fputs("[RimeLiquid] TISDisableInputSource returned status \(status)\n", stderr)
                ok = false
            }
        }
        return ok
    }

    private static func isInputMode(_ source: TISInputSource) -> Bool {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        let type = Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue() as? String
        return type == (kTISTypeKeyboardInputMode as String)
    }
}
