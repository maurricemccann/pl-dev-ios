import AVFoundation
import SwiftUI

/// Psyclaupse's line to Claude on the PC, one for the whole tab: the call's events, his ask, the mic, and the reply read aloud in Claude's voice
/// (PL Call's /tts, never his). The crown, NOW, Vision mode and Ask all read this, so they can never disagree.
@MainActor @Observable final class PsyLink: NSObject, AVAudioPlayerDelegate {
    enum Line: Equatable { case unknown, open, closed, noKey, down }
    private(set) var line: Line = .unknown
    private(set) var events: [PsyEvent] = []
    private(set) var listening = false
    private(set) var speaking = false
    private(set) var voice = 0.0            // 0...1, how loud the reply is right now
    private(set) var sending = false
    var draft = ""
    var note: String?
    var aloud = UserDefaults.standard.object(forKey: "pldev.psy.aloud") as? Bool ?? true {
        didSet { UserDefaults.standard.set(aloud, forKey: "pldev.psy.aloud"); if !aloud { hush() } }
    }

    private var waitingFrom: Int?           // the last line before his ask; nil when nothing is owed
    private var spokenTo = 0
    private var doneAt: Date?
    private var failedAt: Date?
    private var queue: [String] = []
    private var talk: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private let ear = CaptureDictation()
    private var quiet: Task<Void, Never>?

    var waiting: Bool { waitingFrom != nil }
    func mood(at now: Date = .now) -> PsyMood {
        PsyLogic.mood(connected: line == .open || line == .unknown, asks: PsyLogic.openAsks(events), listening: listening, speaking: speaking, waiting: waiting,
                      failed: failedAt.map { now.timeIntervalSince($0) < 6 } ?? false, justDone: doneAt.map { now.timeIntervalSince($0) < 3 } ?? false)
    }

    /// What it is doing this second, in words.
    func now(_ mood: PsyMood) -> String {
        switch mood {
        case .idle: line == .unknown ? "Connecting to the PC." : "Standby. Tap the core to talk."
        case .listen: draft.isEmpty ? "Listening for your ask." : draft
        case .think: PsyLogic.replies(events, after: waitingFrom ?? .max).last?.text ?? "Your main Claude is working."
        case .ask: "A question waits for your tap in Approvals."
        case .speak: "Reading the reply aloud. Tap the core to stop."
        case .done: "Done."
        case .error: note ?? "Something failed."
        case .down:
            switch line {
            case .noKey: "Claude needs the call address and key in your config."
            case .closed: "The Claude window on the PC is closed."
            default: "The PC did not answer: is it awake and on Tailscale?"
            }
        }
    }

    // MARK: the call

    private func send(_ plan: RequestPlan, _ model: AppModel, idempotent: Bool = true, timeout: TimeInterval) async throws -> Data {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil else {
            line = .noKey
            throw PlainError(message: "Claude needs the call address and key in your config.")
        }
        return try await http.send(plan, idempotent: idempotent, extraHeaders: ["X-Call-Key": key], timeout: timeout, cache: false)
    }

    func refresh(model: AppModel) async {
        do {
            let s = try await send(RequestPlan(origin: "call", path: "rc/api/sessions"), model, timeout: 8)
            let title = ((try? JSONSerialization.jsonObject(with: s)) as? [[String: Any]])?.first?["title"] as? String ?? ""
            let d = try await send(RequestPlan(origin: "call", path: "rc/api/sessions/call/events", query: ["limit": "80"]), model, timeout: 8)
            if let fresh = PsyEvent.parse(d) { events = fresh }
            line = title.contains("window closed") ? .closed : .open
        } catch is CancellationError { return
        } catch { if line != .noKey { line = .down }; return }
        guard let from = waitingFrom else { return }
        for e in PsyLogic.replies(events, after: max(from, spokenTo)) {
            spokenTo = e.seq
            if aloud { say(e.text, model: model) }
        }
        if PsyLogic.turnEnded(events, after: from) { waitingFrom = nil; doneAt = .now }
    }

    /// Sends the draft to his main Claude window. A key typed by mistake is taken out first; a send that fails keeps his words.
    func ask(model: AppModel) async {
        let (text, removed) = PsyLogic.scrub(draft.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty, !sending else { return }
        sending = true; defer { sending = false }
        hush()
        await refresh(model: model)   // where the conversation stands now, so an old reply is never read as the answer
        guard line == .open else { note = now(.down) + " Your text is still here."; failedAt = .now; return }
        let from = events.map(\.seq).max() ?? 0
        do {
            let body = try JSONSerialization.data(withJSONObject: ["text": text])
            _ = try await send(RequestPlan(origin: "call", method: "POST", path: "rc/api/sessions/call/send", headers: ["content-type": "application/json"], body: body),
                               model, idempotent: false, timeout: 15)
            draft = ""; waitingFrom = from; spokenTo = from; failedAt = nil
            note = removed > 0 ? "\(removed == 1 ? "A key was" : "\(removed) keys were") taken out before sending." : nil
            await refresh(model: model)
        } catch { note = "The message did not reach the PC. Your text is still here."; failedAt = .now }
    }

    // MARK: the mic: on-device, sends when he stops talking

    /// The core: stops a reply that is playing, sends what he said if it is listening, otherwise listens.
    func tapCore(model: AppModel) async {
        if speaking { hush(); return }
        if listening { await finish(model: model); return }
        note = nil; draft = ""
        listening = true
        let why = await ear.start(onText: { [weak self] t in Task { @MainActor in self?.hear(t, model: model) } },
                                  onEnd: { [weak self] in Task { @MainActor in await self?.finish(model: model) } })
        if let why { listening = false; note = why; failedAt = .now }
    }

    private func hear(_ t: String, model: AppModel) {
        guard listening else { return }
        draft = t
        quiet?.cancel()
        quiet = Task { try? await Task.sleep(for: .seconds(1.8)); if !Task.isCancelled { await finish(model: model) } }
    }

    private func finish(model: AppModel) async {
        guard listening else { return }   // the recogniser's own end comes after ours: send once
        listening = false
        ear.stop()
        if !draft.isEmpty { await ask(model: model) }
    }

    /// Leaving the tab: the mic and the voice stop. His words stay in the box.
    func leave() { quiet?.cancel(); listening = false; ear.stop(); hush() }

    // MARK: the voice

    private func say(_ text: String, model: AppModel) {
        queue.append(String(text.prefix(700)))
        if queue.count > 3 { queue.removeFirst(queue.count - 3) }   // behind on a long turn: the newest lines matter
        guard talk == nil else { return }
        talk = Task {
            while !queue.isEmpty, !Task.isCancelled { await play(queue.removeFirst(), model: model) }
            if !Task.isCancelled { talk = nil }
        }
    }

    private func play(_ text: String, model: AppModel) async {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["text": text])
            let wav = try await send(RequestPlan(origin: "call", method: "POST", path: "tts", headers: ["content-type": "application/json"], body: body), model, timeout: 60)
            guard !Task.isCancelled, !listening else { return }
            try PLAudio.speaking()
            let p = try AVAudioPlayer(data: wav)
            p.delegate = self; p.isMeteringEnabled = true
            guard p.play() else { note = "The voice would not play."; return }
            player = p; speaking = true
            while speaking, !Task.isCancelled {
                p.updateMeters()
                voice = min(1, max(0, (Double(p.averagePower(forChannel: 0)) + 40) / 35))
                try? await Task.sleep(for: .milliseconds(60))
            }
        } catch { if !Task.isCancelled { note = "The reply could not be read aloud. It is written in Call." } }
    }

    func hush() {
        talk?.cancel(); talk = nil; queue = []
        player?.stop(); player = nil; voice = 0
        if speaking { speaking = false; PLAudio.release() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.speaking else { return }
            self.speaking = false; self.voice = 0; self.player = nil
            if self.queue.isEmpty { PLAudio.release() }
        }
    }
}
