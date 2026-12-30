import Foundation

/// A single candidate item returned by librime for the current page.
public struct Candidate: Sendable, Equatable, Hashable {
    public let index: Int
    public let label: String
    public let text: String
    public let comment: String?

    public init(index: Int, label: String, text: String, comment: String? = nil) {
        self.index = index
        self.label = label
        self.text = text
        self.comment = comment?.isEmpty == true ? nil : comment
    }
}

/// Preedit (composing) string and UTF-8 byte offsets reported by librime.
public struct Preedit: Sendable, Equatable {
    public let text: String
    /// Character offset of the caret in `text`.
    public let caretCharacterOffset: Int
    /// Highlighted character range inside `text`.
    public let selectionRange: Range<Int>

    public init(text: String, caretCharacterOffset: Int, selectionRange: Range<Int>) {
        self.text = text
        self.caretCharacterOffset = caretCharacterOffset
        self.selectionRange = selectionRange
    }

    public var isEmpty: Bool { text.isEmpty }
}

/// Immutable snapshot of the current candidate page.
public struct CandidatePage: Sendable, Equatable {
    public let pageNumber: Int
    public let pageSize: Int
    public let isLastPage: Bool
    public let highlightedIndex: Int
    public let candidates: [Candidate]

    public init(
        pageNumber: Int,
        pageSize: Int,
        isLastPage: Bool,
        highlightedIndex: Int,
        candidates: [Candidate]
    ) {
        self.pageNumber = pageNumber
        self.pageSize = pageSize
        self.isLastPage = isLastPage
        self.highlightedIndex = highlightedIndex
        self.candidates = candidates
    }

    public var hasPreviousPage: Bool { pageNumber > 0 }
    public var hasNextPage: Bool { !isLastPage }
    public var isEmpty: Bool { candidates.isEmpty }
}

/// Complete immutable UI-ready composition snapshot produced by `RimeSession`.
public struct CompositionSnapshot: Sendable, Equatable {
    public let preedit: Preedit?
    public let commitPreview: String?
    public let page: CandidatePage?

    public init(preedit: Preedit?, commitPreview: String?, page: CandidatePage?) {
        self.preedit = preedit
        self.commitPreview = commitPreview
        self.page = page
    }

    public var isComposing: Bool {
        if let preedit, !preedit.isEmpty { return true }
        if let page, !page.isEmpty { return true }
        return false
    }

    public static let empty = CompositionSnapshot(preedit: nil, commitPreview: nil, page: nil)
}

/// Current Rime engine mode & schema status.
public struct EngineStatus: Sendable, Equatable {
    public let schemaId: String
    public let schemaName: String
    public let isDisabled: Bool
    public let isComposing: Bool
    public let isAsciiMode: Bool
    public let isFullShape: Bool
    public let isSimplified: Bool
    public let isTraditional: Bool
    public let isAsciiPunct: Bool

    public init(
        schemaId: String,
        schemaName: String,
        isDisabled: Bool,
        isComposing: Bool,
        isAsciiMode: Bool,
        isFullShape: Bool,
        isSimplified: Bool,
        isTraditional: Bool,
        isAsciiPunct: Bool
    ) {
        self.schemaId = schemaId
        self.schemaName = schemaName
        self.isDisabled = isDisabled
        self.isComposing = isComposing
        self.isAsciiMode = isAsciiMode
        self.isFullShape = isFullShape
        self.isSimplified = isSimplified
        self.isTraditional = isTraditional
        self.isAsciiPunct = isAsciiPunct
    }

    public var shortModeBadge: String {
        isAsciiMode ? "A" : "中"
    }
}

/// Available schema entry from librime.
public struct SchemaInfo: Sendable, Equatable, Hashable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Notifications emitted asynchronously by librime (deploy, schema switch, option toggle).
public enum RimeNotification: Sendable, Equatable {
    case deployStarted
    case deploySucceeded
    case deployFailed
    case schemaChanged(schemaId: String, schemaName: String)
    case optionChanged(option: String, enabled: Bool)
    case other(type: String, value: String)
}

/// Platform-independent key modifiers mapped to Rime's X11 modifier mask.
public struct KeyModifiers: OptionSet, Sendable, Equatable {
    public let rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    public static let shift    = KeyModifiers(rawValue: 1 << 0)
    public static let lock     = KeyModifiers(rawValue: 1 << 1)
    public static let control  = KeyModifiers(rawValue: 1 << 2)
    public static let option   = KeyModifiers(rawValue: 1 << 3) // Alt / Mod1
    public static let command  = KeyModifiers(rawValue: 1 << 26) // Super
    public static let release  = KeyModifiers(rawValue: 1 << 30) // KeyUp
}

/// Normalized key event passed to `RimeSession`.
public struct RimeKeyEvent: Sendable, Equatable {
    public let keycode: Int32
    public let modifiers: KeyModifiers

    public init(keycode: Int32, modifiers: KeyModifiers = []) {
        self.keycode = keycode
        self.modifiers = modifiers
    }
}

/// Result of feeding a key or candidate action into `RimeSession`.
public struct KeyProcessResult: Sendable, Equatable {
    public let handled: Bool
    public let committedText: String?
    public let snapshot: CompositionSnapshot
    public let status: EngineStatus?

    public init(
        handled: Bool,
        committedText: String?,
        snapshot: CompositionSnapshot,
        status: EngineStatus?
    ) {
        self.handled = handled
        self.committedText = committedText
        self.snapshot = snapshot
        self.status = status
    }
}
