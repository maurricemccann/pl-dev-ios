import SwiftUI
import UserNotifications

// Duet's tap rows on the Today tab (S361·c3a9 lane duet-card; his 12-02 5:18 AM: "Shouldn't it be here"). One place: Today.
// pl-cron relays Duet's DUET - TAP FEED doc into `api/pldev/duet`, and his taps go back by `api/pldev/duet/tap`.
// The words are a closed set: never SEND, money, ads or pins (Sending a draft stays in Duet's own chat).

@MainActor @Observable final class DuetModel {
    static let shared = DuetModel()

    struct Row: Decodable, Identifiable {
        let id: String, what: String, words: [String]
        var tapped: Tapped?
        struct Tapped: Decodable { let word: String }
    }
    struct Feed: Decodable { var pulse: [String] = []; var rows: [Row] = []; var updated: String = "" }

    static let words: Set<String> = ["APPROVE", "SKIP", "LATER", "DONE", "HOLD", "DO", "DROP"]
    var feed = Feed()
    var note: String?
    /// The row he just tapped, open for undo for 10 seconds.
    var undoRow: String?

    func load(model: AppModel) async {
        do {
            var next = try await Console.get("api/pldev/duet", Feed.self, model: model)
            next.rows = next.rows.map { Row(id: $0.id, what: $0.what, words: $0.words.filter { Self.words.contains($0) }, tapped: $0.tapped) }
            let d = UserDefaults.standard
            if !next.updated.isEmpty, next.updated != d.string(forKey: "pldev.duet.seen") {
                d.set(next.updated, forKey: "pldev.duet.seen")
                await notice(next)
            }
            feed = next; note = nil
        } catch { note = "Duet did not answer, so this may be old. \(plainSentence(error))" }
    }

    /// One local notice when the feed changes, at most 5 a day (his attention is the budget).
    private func notice(_ next: Feed) async {
        let d = UserDefaults.standard, key = "pldev.duet.notices"
        let today = Date().formatted(.iso8601.year().month().day())
        guard d.bool(forKey: "pldev.notify") else { return }
        let open = next.rows.filter { $0.tapped == nil }.count
        guard open > 0 else { return }
        let seen = d.string(forKey: key + ".day") == today ? d.integer(forKey: key) : 0
        guard seen < 5 else { return }
        d.set(today, forKey: key + ".day"); d.set(seen + 1, forKey: key)
        _ = await NotificationHub.shared.post(id: "needs.duet", title: "Duet", body: "\(open) waiting on a tap.", category: nil, link: nil)
    }

    func tap(_ row: Row, _ word: String, model: AppModel) async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": row.id, "word": word], model: model)
            note = nil
            await load(model: model)
            undoRow = row.id
            Task { try? await Task.sleep(for: .seconds(10)); if undoRow == row.id { undoRow = nil } }
        } catch { note = "Not sent: \(error.localizedDescription) The row stays." }
    }

    func undo(_ row: Row, model: AppModel) async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": row.id, "undo": true], model: model)
            undoRow = nil; note = nil
            await load(model: model)
        } catch { note = "Not undone: \(error.localizedDescription)" }
    }
}

/// The card: Duet's short lines, then each row with its words as buttons. Draws nothing until Duet has written something.
struct DuetCard: View {
    let model: AppModel
    let state = DuetModel.shared

    var body: some View {
        if !state.feed.rows.isEmpty || !state.feed.pulse.isEmpty || state.note != nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("Duet").plFont(.callout, emphasized: true)
                ForEach(state.feed.pulse, id: \.self) { Text($0).plFont(.footnote) }
                if let n = state.note { Text(n).plFont(.footnote).foregroundStyle(.secondary) }
                ForEach(state.feed.rows) { r in
                    DuetRowView(row: r, undoable: state.undoRow == r.id,
                                tap: { w in Task { await state.tap(r, w, model: model) } },
                                undo: { Task { await state.undo(r, model: model) } })
                }
                Text("A tap reaches Duet's doc within 10 minutes; Duet acts on it at its next run, or now if you say CHECK TAPS in Duet. Sending a draft stays in Duet's own chat.").plFont(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One Duet row: its words as buttons, or what he tapped with a 10 second undo. Kept apart so the compiler checks it alone.
struct DuetRowView: View {
    let row: DuetModel.Row
    let undoable: Bool
    let tap: (String) -> Void
    let undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.what).plFont(.callout)
            if let t = row.tapped { sent(t.word) } else { words }
        }
    }

    private func sent(_ word: String) -> some View {
        HStack {
            Text("\(word.capitalized) sent").plFont(.footnote).foregroundStyle(.secondary)
            if undoable { Button("Undo", action: undo).buttonStyle(.bordered) }
        }
        .frame(minHeight: PLMetric.touch)
    }

    private var words: some View {
        HStack {
            ForEach(row.words, id: \.self) { w in
                if w == "APPROVE" || w == "DO" {
                    Button(w.capitalized) { tap(w) }.buttonStyle(.borderedProminent)
                } else {
                    Button(w.capitalized) { tap(w) }.buttonStyle(.bordered)
                }
            }
        }
        .frame(minHeight: PLMetric.touch)
    }
}

/// Send to Duet on a Suggestions lead (his 12-02 5:52 AM): one DO tap as LEAD-<id>, kept on the phone so the button shows once.
/// A lead Duet already made a row is hidden from Suggestions by the caller, so there is never a second button for it.
struct SendToDuet: View {
    let id: String
    let model: AppModel
    @State private var sent = false
    @State private var undoable = false
    @State private var note: String?

    var body: some View {
        HStack {
            if sent {
                Text("Sent to Duet").plFont(.footnote).foregroundStyle(.secondary)
                if undoable { Button("Undo") { Task { await undo() } }.buttonStyle(.bordered) }
            } else {
                Button("Send to Duet") { Task { await send() } }.buttonStyle(.bordered)
            }
            if let n = note { Text(n).plFont(.caption2).foregroundStyle(.secondary) }
        }
        .frame(minHeight: PLMetric.touch)
        .onAppear { sent = UserDefaults.standard.stringArray(forKey: "pldev.duet.sentLeads")?.contains(id) ?? false }
    }

    private func mark(_ on: Bool) {
        let d = UserDefaults.standard
        var s = Set(d.stringArray(forKey: "pldev.duet.sentLeads") ?? [])
        if on { s.insert(id) } else { s.remove(id) }
        d.set(Array(s), forKey: "pldev.duet.sentLeads")
        sent = on
    }

    private func send() async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": id, "word": "DO"], model: model)
            mark(true); note = nil; undoable = true
            try? await Task.sleep(for: .seconds(10)); undoable = false
        } catch {
            if error.localizedDescription.contains("already tapped") { mark(true) } else { note = "Not sent: \(error.localizedDescription)" }
        }
    }

    private func undo() async {
        do {
            try await Console.post("api/pldev/duet/tap", ["id": id, "undo": true], model: model)
            mark(false); undoable = false; note = nil
        } catch { note = "Not undone: \(error.localizedDescription)" }
    }
}
