import SwiftUI

// The PC app's NOW panel, Vision mode and Activity drawer, on the phone (his ask 12-21: "up to par with what we have on the desktop").

/// NOW: what it is doing this second. The whole panel opens Vision mode, or Approvals when a question waits.
struct PsyNow: View {
    let link: PsyLink
    var open: () -> Void
    var approvals: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let mood = link.mood(at: t.date)
            SwiftUI.Button(action: mood == .ask ? approvals : open) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        HUDLabel("NOW")
                        Spacer()
                        Text(mood.word).font(Font.pl(.caption, design: .monospaced)).foregroundStyle(mood == .ask || mood == .error ? PLOS.warn : .secondary)
                        Image(systemName: mood == .ask ? "chevron.right" : "arrow.up.left.and.arrow.down.right").font(Font.pl(.caption2)).foregroundStyle(.secondary)
                    }
                    Text(link.now(mood)).font(Font.pl(.footnote)).lineLimit(3).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: PLMetric.touch, alignment: .leading)
                .padding(14).contentShape(Rectangle())
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .hudFrame()
            }
            .buttonStyle(.plain)
            .accessibilityHint(mood == .ask ? "Opens Approvals" : "Opens Vision mode")
        }
    }
}

/// Vision mode: the core alone on the dark, his name, the mood and the last words. Tap the core to talk, to send, or to stop the voice.
struct PsyVision: View {
    let model: AppModel
    let link: PsyLink
    var go: (JarvisRoom) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { g in
            TimelineView(.periodic(from: .now, by: 1)) { t in
                let mood = link.mood(at: t.date)
                VStack(spacing: 18) {
                    HStack {
                        round("Close Vision mode", "xmark") { dismiss() }
                        Spacer()
                        round(link.aloud ? "Stop reading replies aloud" : "Read replies aloud", link.aloud ? "speaker.wave.2.fill" : "speaker.slash.fill") { link.aloud.toggle() }
                    }
                    Text("Psyclaupse").plHand(40, relativeTo: .largeTitle).foregroundStyle(PLOS.reactor)
                    Spacer(minLength: 0)
                    SwiftUI.Button { Task { await link.tapCore(model: model) } } label: {
                        PsyOrb(mood: mood, voice: link.voice, size: min(g.size.width, g.size.height * 0.5)).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(mood == .down || link.sending)
                    .accessibilityLabel(mood == .speak ? "Stop the voice" : mood == .listen ? "Send what I said" : "Talk to Psyclaupse")
                    Text(mood.word.uppercased()).font(Font.pl(.subheadline, design: .monospaced)).kerning(2).foregroundStyle(mood == .ask ? PLOS.warn : PLOS.reactor)
                    ScrollView { Text(link.now(mood)).font(Font.pl(.body)).multilineTextAlignment(.center).frame(maxWidth: .infinity) }.frame(maxHeight: 130)
                    if let note = link.note, mood != .error { Text(note).font(Font.pl(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    if let why = EyeGPU.failure { Text("The eye could not be drawn (\(why)), so the dots stand in. Tell the session this line.").font(Font.pl(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        if mood == .ask { way("Answer it", "checkmark.seal") { leave(.approvals) } }
                        way("Type instead", "keyboard") { leave(.ask) }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { Color(hex: 0x0b0906).ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(PLHaptic.select, trigger: link.listening)
        // a full screen has no swipe of its own: down closes it, and so does VoiceOver's escape
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in if v.translation.height > 120, abs(v.translation.width) < 80 { dismiss() } })
        .accessibilityAction(.escape) { dismiss() }
        .onDisappear { link.leave() }
    }

    private func leave(_ r: JarvisRoom) { dismiss(); go(r) }
    private func round(_ label: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        SwiftUI.Button(action: act) { Image(systemName: icon).frame(width: 44, height: 44).contentShape(Circle()) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel(label)
    }
    private func way(_ title: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        SwiftUI.Button(action: act) { Label(title, systemImage: icon).font(Font.pl(.subheadline)).padding(.horizontal, 16).frame(minHeight: PLMetric.touch) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
    }
}

/// Activity: reminders still to come, what it did by voice on the PC, and what he asked on the call. An ask goes back in the box with a tap.
struct PsyActivity: View {
    let model: AppModel
    let link: PsyLink
    var again: () -> Void
    private struct Done: Decodable { let at: Double; let kind: String; let text: String; let result: String? }
    private struct Remind: Decodable { let at: Double; let text: String }
    private struct Reply: Decodable { let activity: [Done]; let reminders: [Remind] }
    @State private var r: Reply?
    @State private var failure: String?

    var body: some View {
        List {
            HUDSection("Reminders") {
                if let failure { Text(failure).font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                else if let r {
                    if r.reminders.isEmpty { Text("None set. Say \"Psyclaupse, remind me in ten minutes\" at the PC.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                    ForEach(Array(r.reminders.enumerated()), id: \.offset) { _, x in
                        LabeledContent(x.text, value: Date(timeIntervalSince1970: x.at).formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                    }
                } else { ProgressView() }
            }
            HUDSection("Done by voice") {
                if let r {
                    if r.activity.isEmpty { Text("Nothing yet.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                    ForEach(Array(r.activity.enumerated()), id: \.offset) { _, x in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(x.text).font(Font.pl(.subheadline))
                            if let d = x.result { Text(d).font(Font.pl(.caption)).foregroundStyle(.secondary) }
                            Text((x.kind == "ask" ? "To Claude" : x.kind == "reminder" ? "Reminder" : "On the PC, instant") + " · "
                                 + Date(timeIntervalSince1970: x.at).formatted(.relative(presentation: .named))).font(Font.pl(.caption2)).foregroundStyle(.secondary)
                        }
                    }
                } else if failure == nil { ProgressView() }
            }
            HUDSection("What you asked on the call") {
                let asks = link.events.filter { $0.isMessage && $0.role != "assistant" }.reversed()
                if asks.isEmpty { Text("Nothing in the last 80 lines.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                ForEach(Array(asks)) { e in
                    SwiftUI.Button { link.draft = e.text; again() } label: { Text(e.text).font(Font.pl(.subheadline)).lineLimit(3).frame(maxWidth: .infinity, minHeight: PLMetric.touch, alignment: .leading).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityHint("Puts it back in the Call box")
                }
            }
        }
        .plGround()
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil else { failure = "This needs the call address and key in your config."; return }
        do {
            let d = try await http.send(RequestPlan(origin: "call", path: "psyclaupse"), extraHeaders: ["X-Call-Key": key], timeout: 10, cache: false)
            r = try JSONDecoder().decode(Reply.self, from: d); failure = nil
        } catch HTTPClient.Failure.http(404) { failure = "PL Call on the PC needs a restart before it can send this."
        } catch { failure = "The PC did not answer. Pull to try again." }
    }
}

/// Ask: his main Claude, typed or spoken, with the Oracle when that window is closed.
struct JarvisAskRoom: View {
    let model: AppModel
    @Bindable var link: PsyLink
    var approvals: () -> Void
    @State private var oracle = false

    var body: some View {
        if oracle {
            VStack(spacing: 0) {
                SwiftUI.Button("Back to Claude") { oracle = false }.frame(minHeight: PLMetric.touch)
                JarvisView(model: model)   // the Oracle and the other brains, as before
            }
        } else {
            let lines = link.events.filter(\.isMessage)
            VStack(spacing: 0) {
                if link.line == .closed {
                    VStack(spacing: 8) {
                        Text("The Claude window on the PC is closed, so Claude cannot hear you.").font(Font.pl(.subheadline))
                        SwiftUI.Button("Ask the Oracle instead") { oracle = true }.buttonStyle(.borderedProminent).frame(minHeight: PLMetric.touch)
                    }.padding()
                } else if link.line == .unknown { ProgressView().padding() }
                if PsyLogic.openAsks(link.events) > 0 {
                    SwiftUI.Button(action: approvals) { Label("A question waits for your tap", systemImage: "checkmark.seal").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }
                        .buttonStyle(.bordered).tint(PLOS.warn).padding(.horizontal)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { l in
                            let mine = l.role != "assistant"
                            Text(l.text).font(Font.pl(.subheadline)).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                                .background(mine ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }
                        if lines.isEmpty, link.line == .open { Text("Ask Claude here. It reaches your main Claude window as a message.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
                    }.padding()
                }
                .defaultScrollAnchor(.bottom)
                if let note = link.note ?? (link.line == .down || link.line == .noKey ? link.now(.down) : nil) {
                    Text(note).font(Font.pl(.caption)).foregroundStyle(.secondary).padding(.horizontal)
                }
                HStack(spacing: 4) {
                    tool(link.aloud ? "Stop reading replies aloud" : "Read replies aloud", link.aloud ? "speaker.wave.2.fill" : "speaker.slash.fill") { link.aloud.toggle() }
                    TextField(link.listening ? "Listening" : "Ask Claude", text: $link.draft, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).disabled(link.listening)
                    tool(link.speaking ? "Stop the voice" : link.listening ? "Send what I said" : "Talk", link.speaking || link.listening ? "stop.circle.fill" : "mic.fill") { Task { await link.tapCore(model: model) } }
                        .disabled(link.line != .open)
                    tool("Send", "arrow.up.circle.fill") { Task { await link.ask(model: model) } }
                        .disabled(link.line == .closed || link.sending || link.listening || link.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding([.horizontal, .bottom])
            }
            .plGround()
        }
    }

    private func tool(_ label: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        SwiftUI.Button(action: act) { Image(systemName: icon).font(Font.pl(.title3)).frame(minWidth: 44, minHeight: PLMetric.touch) }.accessibilityLabel(label)
    }
}
