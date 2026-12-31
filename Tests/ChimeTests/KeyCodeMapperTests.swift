import Testing
@testable import RimeEngine

@Suite("KeyCodeMapper")
struct KeyCodeMapperTests {
    @Test("Maps ASCII printable characters cleanly")
    func mapsAsciiLetters() {
        let ev = KeyCodeMapper.mapKey(
            macKeyCode: 0x00,
            characters: "a",
            charactersIgnoringModifiers: "a",
            macModifierFlags: 0
        )
        #expect(ev == RimeKeyEvent(keycode: 0x61, modifiers: []))
    }

    @Test("Maps navigation & control keys to X11 keysyms")
    func mapsSpecialKeys() {
        let ret = KeyCodeMapper.mapKey(macKeyCode: 0x24, characters: "\r", charactersIgnoringModifiers: "\r", macModifierFlags: 0)
        #expect(ret?.keycode == KeyCodeMapper.xkReturn)

        let bs = KeyCodeMapper.mapKey(macKeyCode: 0x33, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", macModifierFlags: 0)
        #expect(bs?.keycode == KeyCodeMapper.xkBackSpace)

        let esc = KeyCodeMapper.mapKey(macKeyCode: 0x35, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", macModifierFlags: 0)
        #expect(esc?.keycode == KeyCodeMapper.xkEscape)

        let down = KeyCodeMapper.mapKey(macKeyCode: 0x7d, characters: nil, charactersIgnoringModifiers: nil, macModifierFlags: 0)
        #expect(down?.keycode == KeyCodeMapper.xkDown)
    }

    @Test("Maps Ctrl+grave using charactersIgnoringModifiers for Rime switcher")
    func mapsCtrlGrave() {
        let ev = KeyCodeMapper.mapKey(
            macKeyCode: 0x32,
            characters: "\0",
            charactersIgnoringModifiers: "`",
            macModifierFlags: KeyCodeMapper.macControlFlag
        )
        #expect(ev == RimeKeyEvent(keycode: 0x60, modifiers: [.control]))
    }

    @Test("Maps modifier-only Shift keycodes")
    func mapsModifierKeys() {
        #expect(KeyCodeMapper.mapModifierKeyCode(0x38) == KeyCodeMapper.xkShiftL)
        #expect(KeyCodeMapper.mapModifierKeyCode(0x3c) == KeyCodeMapper.xkShiftR)
        #expect(KeyCodeMapper.mapModifierKeyCode(0x00) == nil)
    }
}
