import CLibrime
import Foundation

/// Safe RAII wrapper around a single `RimeSessionId`.
/// Each `IMKInputController` instance (or test harness) owns its own `RimeSession`.
public final class RimeSession: @unchecked Sendable {
    private let api: UnsafeMutablePointer<RimeApi>
    public private(set) var sessionId: RimeSessionId

    internal init(api: UnsafeMutablePointer<RimeApi>, sessionId: RimeSessionId) {
        self.api = api
        self.sessionId = sessionId
    }

    deinit {
        if sessionId != 0 {
            _ = api.pointee.destroy_session?(sessionId)
            sessionId = 0
        }
    }

    /// Ensure the session is still alive in librime (re-creates transparently after a deploy).
    @discardableResult
    public func ensureAlive() -> Bool {
        if sessionId != 0 && api.pointee.find_session?(sessionId) == True {
            return true
        }
        let fresh = api.pointee.create_session?() ?? 0
        sessionId = fresh
        return fresh != 0
    }

    /// Feed a normalized key event into librime and return the resulting commit + snapshot + status.
    public func processKey(_ key: RimeKeyEvent) -> KeyProcessResult {
        guard ensureAlive() else {
            return KeyProcessResult(handled: false, committedText: nil, snapshot: .empty, status: nil)
        }
        let handled = api.pointee.process_key?(sessionId, key.keycode, key.modifiers.rawValue) == True
        let committed = consumeCommit()
        let snap = snapshot()
        let st = status()
        return KeyProcessResult(handled: handled, committedText: committed, snapshot: snap, status: st)
    }

    /// Select a candidate by 0-based index on the currently displayed page (e.g. mouse click).
    public func selectCandidate(onCurrentPage index: Int) -> KeyProcessResult {
        guard ensureAlive(), index >= 0 else {
            return KeyProcessResult(handled: false, committedText: nil, snapshot: .empty, status: nil)
        }
        let handled = api.pointee.select_candidate_on_current_page?(sessionId, index) == True
        let committed = consumeCommit()
        return KeyProcessResult(handled: handled, committedText: committed, snapshot: snapshot(), status: status())
    }

    /// Move highlight to a 0-based index on the current page without committing.
    public func highlightCandidate(onCurrentPage index: Int) -> KeyProcessResult {
        guard ensureAlive(), index >= 0 else {
            return KeyProcessResult(handled: false, committedText: nil, snapshot: .empty, status: nil)
        }
        let handled = api.pointee.highlight_candidate_on_current_page?(sessionId, index) == True
        return KeyProcessResult(handled: handled, committedText: nil, snapshot: snapshot(), status: status())
    }

    /// Page forward or backward in the candidate list (e.g. mouse scroll or paging button).
    public func changePage(backward: Bool) -> KeyProcessResult {
        guard ensureAlive() else {
            return KeyProcessResult(handled: false, committedText: nil, snapshot: .empty, status: nil)
        }
        var handled = api.pointee.change_page?(sessionId, backward ? True : False) == True
        if !handled {
            // Fallback to standard X11 Page_Up / Page_Down keysyms if a schema routes paging via key_binder
            let fallbackKeysym: Int32 = backward ? 0xff55 : 0xff56
            handled = api.pointee.process_key?(sessionId, fallbackKeysym, 0) == True
        }
        return KeyProcessResult(handled: handled, committedText: nil, snapshot: snapshot(), status: status())
    }

    /// Commit any pending composition immediately (e.g. when focus leaves the text field).
    public func commitComposition() -> String? {
        guard ensureAlive() else { return nil }
        _ = api.pointee.commit_composition?(sessionId)
        return consumeCommit()
    }

    /// Discard any pending composition cleanly.
    public func clearComposition() {
        guard ensureAlive() else { return }
        api.pointee.clear_composition?(sessionId)
    }

    public var isAsciiMode: Bool {
        guard ensureAlive() else { return false }
        return "ascii_mode".withCString { api.pointee.get_option?(sessionId, $0) == True }
    }

    /// Toggle `ascii_mode` directly and return the new state.
    @discardableResult
    public func toggleAsciiMode() -> Bool {
        guard ensureAlive() else { return false }
        let next = !isAsciiMode
        "ascii_mode".withCString { api.pointee.set_option?(sessionId, $0, next ? True : False) }
        return next
    }

    public func setAsciiMode(_ enabled: Bool) {
        guard ensureAlive() else { return }
        "ascii_mode".withCString { api.pointee.set_option?(sessionId, $0, enabled ? True : False) }
    }

    @discardableResult
    public func selectSchema(_ schemaId: String) -> Bool {
        guard ensureAlive() else { return false }
        return schemaId.withCString { api.pointee.select_schema?(sessionId, $0) == True }
    }

    /// Read current composition & candidate page snapshot without mutating state.
    public func snapshot() -> CompositionSnapshot {
        guard ensureAlive() else { return .empty }
        var ctx = rime_liquid_make_context()
        guard api.pointee.get_context?(sessionId, &ctx) == True else { return .empty }
        defer { _ = api.pointee.free_context?(&ctx) }

        let preedit: Preedit?
        if let rawPreedit = ctx.composition.preedit {
            let text = String(cString: rawPreedit)
            if !text.isEmpty {
                let caret = utf8ByteOffsetToCharIndex(Int(ctx.composition.cursor_pos), in: text)
                let selStart = utf8ByteOffsetToCharIndex(Int(ctx.composition.sel_start), in: text)
                let selEnd = utf8ByteOffsetToCharIndex(Int(ctx.composition.sel_end), in: text)
                let clampedStart = min(selStart, text.count)
                let clampedEnd = max(clampedStart, min(selEnd, text.count))
                preedit = Preedit(
                    text: text,
                    caretCharacterOffset: min(caret, text.count),
                    selectionRange: clampedStart..<clampedEnd
                )
            } else {
                preedit = nil
            }
        } else {
            preedit = nil
        }

        let commitPreview = ctx.commit_text_preview.map { String(cString: $0) }

        let menu = ctx.menu
        let count = Int(menu.num_candidates)
        let page: CandidatePage?
        if count > 0, let rawCandidates = menu.candidates {
            let selectKeys = menu.select_keys.map { Array(String(cString: $0)) }
            var candidates: [Candidate] = []
            candidates.reserveCapacity(count)

            for i in 0..<count {
                let raw = rawCandidates[i]
                let text = raw.text.map { String(cString: $0) } ?? ""
                let comment = raw.comment.map { String(cString: $0) }

                let label: String
                if let labelsPtr = ctx.select_labels, let labelC = labelsPtr[i] {
                    label = String(cString: labelC)
                } else if let selectKeys, i < selectKeys.count {
                    label = String(selectKeys[i])
                } else {
                    label = "\(i + 1)"
                }

                candidates.append(Candidate(index: i, label: label, text: text, comment: comment))
            }

            page = CandidatePage(
                pageNumber: Int(menu.page_no),
                pageSize: Int(menu.page_size),
                isLastPage: menu.is_last_page == True,
                highlightedIndex: max(0, min(Int(menu.highlighted_candidate_index), count - 1)),
                candidates: candidates
            )
        } else {
            page = nil
        }

        return CompositionSnapshot(preedit: preedit, commitPreview: commitPreview, page: page)
    }

    public func status() -> EngineStatus? {
        guard ensureAlive() else { return nil }
        var st = rime_liquid_make_status()
        guard api.pointee.get_status?(sessionId, &st) == True else { return nil }
        defer { _ = api.pointee.free_status?(&st) }

        return EngineStatus(
            schemaId: st.schema_id.map { String(cString: $0) } ?? "",
            schemaName: st.schema_name.map { String(cString: $0) } ?? "",
            isDisabled: st.is_disabled == True,
            isComposing: st.is_composing == True,
            isAsciiMode: st.is_ascii_mode == True,
            isFullShape: st.is_full_shape == True,
            isSimplified: st.is_simplified == True,
            isTraditional: st.is_traditional == True,
            isAsciiPunct: st.is_ascii_punct == True
        )
    }

    private func consumeCommit() -> String? {
        var commit = rime_liquid_make_commit()
        guard api.pointee.get_commit?(sessionId, &commit) == True else { return nil }
        defer { _ = api.pointee.free_commit?(&commit) }
        return commit.text.map { String(cString: $0) }
    }

    private func utf8ByteOffsetToCharIndex(_ byteOffset: Int, in string: String) -> Int {
        guard byteOffset > 0 else { return 0 }
        let utf8 = string.utf8
        let clamped = min(byteOffset, utf8.count)
        let utf8Index = utf8.index(utf8.startIndex, offsetBy: clamped)
        let validIndex = utf8Index.samePosition(in: string) ?? string.endIndex
        return string.distance(from: string.startIndex, to: validIndex)
    }
}
