import Foundation

/// Pure mapper translating macOS virtual keyCodes, characters, and modifier flags
/// into X11 keysyms & Rime modifier masks.
public enum KeyCodeMapper {
    // Common X11 KeySym constants expected by librime
    public static let xkBackSpace: Int32 = 0xff08
    public static let xkTab: Int32       = 0xff09
    public static let xkReturn: Int32    = 0xff0d
    public static let xkEscape: Int32    = 0xff1b
    public static let xkDelete: Int32    = 0xffff
    public static let xkHome: Int32      = 0xff50
    public static let xkLeft: Int32      = 0xff51
    public static let xkUp: Int32        = 0xff52
    public static let xkRight: Int32     = 0xff53
    public static let xkDown: Int32      = 0xff54
    public static let xkPageUp: Int32    = 0xff55
    public static let xkPageDown: Int32  = 0xff56
    public static let xkEnd: Int32       = 0xff57
    public static let xkSpace: Int32     = 0x0020
    public static let xkShiftL: Int32    = 0xffe1
    public static let xkShiftR: Int32    = 0xffe2
    public static let xkControlL: Int32  = 0xffe3
    public static let xkControlR: Int32  = 0xffe4
    public static let xkCapsLock: Int32  = 0xffe5
    public static let xkAltL: Int32      = 0xffe9
    public static let xkAltR: Int32      = 0xffea
    public static let xkSuperL: Int32    = 0xffeb
    public static let xkSuperR: Int32    = 0xffec
    public static let xkF1: Int32        = 0xffbe
    public static let xkF2: Int32        = 0xffbf
    public static let xkF3: Int32        = 0xffc0
    public static let xkF4: Int32        = 0xffc1
    public static let xkF5: Int32        = 0xffc2
    public static let xkF6: Int32        = 0xffc3
    public static let xkF7: Int32        = 0xffc4
    public static let xkF8: Int32        = 0xffc5
    public static let xkF9: Int32        = 0xffc6
    public static let xkF10: Int32       = 0xffc7
    public static let xkF11: Int32       = 0xffc8
    public static let xkF12: Int32       = 0xffc9

    // macOS NSEvent.ModifierFlags raw bit positions (stable across macOS AppKit ABI)
    public static let macCapsLockFlag: UInt = 1 << 16
    public static let macShiftFlag: UInt    = 1 << 17
    public static let macControlFlag: UInt  = 1 << 18
    public static let macOptionFlag: UInt   = 1 << 19
    public static let macCommandFlag: UInt  = 1 << 20

    /// Convert raw `NSEvent.ModifierFlags.rawValue` into `KeyModifiers`.
    public static func mapModifiers(macFlags: UInt, isRelease: Bool = false) -> KeyModifiers {
        var result: KeyModifiers = []
        if (macFlags & macShiftFlag) != 0 { result.insert(.shift) }
        if (macFlags & macCapsLockFlag) != 0 { result.insert(.lock) }
        if (macFlags & macControlFlag) != 0 { result.insert(.control) }
        if (macFlags & macOptionFlag) != 0 { result.insert(.option) }
        if (macFlags & macCommandFlag) != 0 { result.insert(.command) }
        if isRelease { result.insert(.release) }
        return result
    }

    /// Map a macOS key event to a `RimeKeyEvent`, returning `nil` if unmappable.
    public static func mapKey(
        macKeyCode: UInt16,
        characters: String?,
        charactersIgnoringModifiers: String?,
        macModifierFlags: UInt,
        isRelease: Bool = false
    ) -> RimeKeyEvent? {
        let modifiers = mapModifiers(macFlags: macModifierFlags, isRelease: isRelease)

        if let special = mapSpecialMacKeyCode(macKeyCode) {
            return RimeKeyEvent(keycode: special, modifiers: modifiers)
        }

        // For Ctrl/Alt combinations, prefer charactersIgnoringModifiers so Ctrl+` or Ctrl+g maps cleanly.
        let source: String?
        if modifiers.contains(.control) || modifiers.contains(.option) {
            source = charactersIgnoringModifiers ?? characters
        } else {
            source = characters ?? charactersIgnoringModifiers
        }

        guard let scalar = source?.unicodeScalars.first else {
            return nil
        }

        let value = scalar.value
        if value >= 0x20 && value <= 0x7e {
            return RimeKeyEvent(keycode: Int32(value), modifiers: modifiers)
        }
        if value == 0x0d || value == 0x0a {
            return RimeKeyEvent(keycode: xkReturn, modifiers: modifiers)
        }
        if value == 0x09 {
            return RimeKeyEvent(keycode: xkTab, modifiers: modifiers)
        }
        if value == 0x1b {
            return RimeKeyEvent(keycode: xkEscape, modifiers: modifiers)
        }
        if value == 0x7f || value == 0x08 {
            return RimeKeyEvent(keycode: xkBackSpace, modifiers: modifiers)
        }

        // Non-ASCII Unicode characters map to X11 Unicode keysym range (0x0100_0000 | codepoint)
        if value > 0x7f {
            return RimeKeyEvent(keycode: Int32(0x0100_0000 | value), modifiers: modifiers)
        }

        return nil
    }

    /// Map modifier-only macOS keyCode (used for `flagsChanged` such as Shift tap-to-toggle).
    public static func mapModifierKeyCode(_ macKeyCode: UInt16) -> Int32? {
        switch macKeyCode {
        case 0x38: return xkShiftL
        case 0x3c: return xkShiftR
        case 0x3b: return xkControlL
        case 0x3e: return xkControlR
        case 0x3a: return xkAltL
        case 0x3d: return xkAltR
        case 0x37: return xkSuperL
        case 0x36: return xkSuperR
        case 0x39: return xkCapsLock
        default: return nil
        }
    }

    private static func mapSpecialMacKeyCode(_ code: UInt16) -> Int32? {
        switch code {
        case 0x24: return xkReturn      // Return
        case 0x4c: return xkReturn      // Numpad Enter
        case 0x30: return xkTab         // Tab
        case 0x31: return xkSpace       // Space
        case 0x33: return xkBackSpace   // Delete (Backspace)
        case 0x75: return xkDelete      // Forward Delete
        case 0x35: return xkEscape      // Escape
        case 0x7b: return xkLeft        // Left Arrow
        case 0x7c: return xkRight       // Right Arrow
        case 0x7e: return xkUp          // Up Arrow
        case 0x7d: return xkDown        // Down Arrow
        case 0x73: return xkHome        // Home
        case 0x77: return xkEnd         // End
        case 0x74: return xkPageUp      // Page Up
        case 0x79: return xkPageDown    // Page Down
        case 0x7a: return xkF1
        case 0x78: return xkF2
        case 0x63: return xkF3
        case 0x76: return xkF4
        case 0x60: return xkF5
        case 0x61: return xkF6
        case 0x62: return xkF7
        case 0x64: return xkF8
        case 0x65: return xkF9
        case 0x6d: return xkF10
        case 0x67: return xkF11
        case 0x6f: return xkF12
        default: return nil
        }
    }
}
