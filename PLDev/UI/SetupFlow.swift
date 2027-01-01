import SwiftUI
import AVFAudio
import Speech
import UserNotifications

/// First-run setup, cloned from how the AI apps onboard (his ask 12-03, "look at how other AI companies do their setups
/// and clone it"): a welcome with one honest line (ChatGPT, Claude), connect (their sign-in; ours is the config file),
/// "what should I call you" (Claude), voice (ChatGPT's voice pick; Jarvis has one board voice, never his, so only on or off), permissions
/// explained before iOS asks (mic; notifications, which Gemini Live needs to run in the background), connected services
/// checked live (Gemini's Connected apps), then start. Every step has Back and Skip; nothing here sends or spends.
/// Steps also swipe (12-30): one 0 to 1 `progress` places every page and dot, so it follows the finger both ways.
struct SetupFlow: View {
    let model: AppModel
    @AppStorage("pldev.setup.done") private var done = false
    @AppStorage("pldev.name") private var name = ""
    @AppStorage("pldev.jarvis.speak") private var speak = false
    @State private var step: Step
    @State private var mic: Bool?
    @State private var notes: Bool?
    @State private var reach: [String: Bool] = [:]
    @FocusState private var naming: Bool
    // GestureState clears itself even when iOS cancels the swipe, so the pages can never stay halfway
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    @AppStorage("pldev.motion") private var motion = "full"

    enum Step: Int, CaseIterable { case welcome, connect, name, voice, permissions, services, start }

    init(model: AppModel) {
        self.model = model
        _step = State(initialValue: model.config == nil ? .welcome : .name)
    }

    private var reduce: Bool { systemReduce || motion == "reduce" }
    private var turn: Animation { reduce ? PLMotion.standard(reduce: true) : .snappy }
    /// The steps a swipe or Back may reach: a phone with its config starts at the name; without one it cannot pass connect.
    private var swipeable: ClosedRange<Int> { model.config == nil ? Step.welcome.rawValue...Step.connect.rawValue : Step.name.rawValue...Step.start.rawValue }

    /// 0 is the first step, 1 the last.
    private func progress(_ width: CGFloat) -> Double {
        SwipePages.position(page: step.rawValue, drag: drag, width: width, in: swipeable) / Double(Step.allCases.count - 1)
    }

    var body: some View {
        GeometryReader { geo in
        let at = progress(geo.size.width) * Double(Step.allCases.count - 1)
        VStack(spacing: 0) {
            HStack {
                if step != .welcome && !(step == .name && model.config != nil) {   // a phone that already had its config starts here
                    Button { withAnimation(turn) { step = Step(rawValue: step.rawValue - 1) ?? .welcome } } label: { Label("Back", systemImage: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                }
                Spacer()
                // dots: where he is, out of the steps that apply
                HStack(spacing: 6) {
                    ForEach(Step.allCases, id: \.self) { s in
                        Circle().fill(Color.secondary.opacity(0.35)).frame(width: 6, height: 6)
                            .overlay(Circle().fill(PLTone.accent).opacity(max(0, 1 - abs(Double(s.rawValue) - at))))
                    }
                }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                Spacer()
                if model.config != nil && step != .start {
                    Button("Skip") { finish() }.frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(.horizontal)
            // only the step and its neighbours exist; the others have nothing to load or ask yet
            ZStack {
                ForEach(Step.allCases.filter { abs($0.rawValue - step.rawValue) <= 1 }, id: \.self) { s in
                    let away = Double(s.rawValue) - at
                    page(s)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, PLSpace.margin * 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .offset(x: reduce ? 0 : away * geo.size.width)
                        .opacity(max(0, 1 - abs(away)))
                        .allowsHitTesting(s == step)
                        .accessibilityHidden(s != step)
                }
            }
            .padding(.vertical, 12)
        }
        .contentShape(Rectangle())
        .gesture(swipe(geo.size.width))
        }
        .onChange(of: model.config != nil) { _, has in if has && step == .connect { withAnimation(turn) { step = .name } } }
        .sensoryFeedback(PLHaptic.select, trigger: step)
    }

    private func swipe(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($drag) { v, held, _ in held = abs(v.translation.width) > abs(v.translation.height) ? v.translation.width : 0 }
            .onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                let to = SwipePages.settle(page: step.rawValue, predicted: v.predictedEndTranslation.width, width: width, in: swipeable)
                withAnimation(turn) { step = Step(rawValue: to) ?? step }
            }
    }

    // MARK: steps

    @ViewBuilder private func page(_ s: Step) -> some View {
        switch s {
        case .welcome: welcome
        case .connect: ConfigGateView(model: model)
        case .name: nameStep
        case .voice: voiceStep
        case .permissions: permissionsStep
        case .services: servicesStep
        case .start: startStep
        }
    }

    private var welcome: some View {
        card("sparkles", "PL DEV", "Your house in your pocket: Psyclaupse, the Second Mind, the Control Room and every tool, talking to your own PC and your own services.",
             note: "Psyclaupse can be wrong. Check anything that matters before you act on it. Nothing leaves your services except what you send.") {
            next("Continue") { step = .connect }
        }
    }

    private var nameStep: some View {
        card("person.crop.circle", "What should Psyclaupse call you?", "Used in the greeting and nowhere else. It stays on this iPhone.") {
            TextField("Your name", text: $name).textContentType(.givenName).submitLabel(.next).focused($naming)
                .padding(.horizontal, 16).frame(minHeight: 50).glassEffect(.regular, in: Capsule())
                .onSubmit { withAnimation(turn) { step = .voice } }
            next(name.trimmingCharacters(in: .whitespaces).isEmpty ? "Not now" : "Continue") { step = .voice }
        }
        // the page may exist before it is on screen, so the keyboard follows the step, not the appearance
        .onAppear { naming = step == .name }
        .onChange(of: step) { _, s in naming = s == .name }
    }

    private var voiceStep: some View {
        card("waveform", "Speak replies aloud?", "Psyclaupse reads its replies in the board's own voice, made on your PC. It never speaks in your voice; that one is kept for what speaks as you.") {
            Toggle("Speak Psyclaupse's replies", isOn: $speak).frame(minHeight: 44).padding(.horizontal, 16).glassEffect(.regular, in: Capsule())
            next("Continue") { step = .permissions }
        }
    }

    private var permissionsStep: some View {
        card("hand.raised", "Two permissions", "Each one is asked only when you tap it, and either can wait. You can change them later in Settings.") {
            permissionRow("mic", "Microphone", "Talk to Psyclaupse, capture by voice.", mic) {
                let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } } == .authorized
                mic = await AVAudioApplication.requestRecordPermission() && speech
            }
            permissionRow("bell.badge", "Notifications", "When something waits for your yes, and Psyclaupse in the background.", notes) {
                notes = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            }
            next("Continue") { step = .services }
        }
        .task {
            mic = AVAudioApplication.shared.recordPermission == .undetermined ? nil : AVAudioApplication.shared.recordPermission == .granted
            let s = await UNUserNotificationCenter.current().notificationSettings()
            notes = s.authorizationStatus == .notDetermined ? nil : s.authorizationStatus == .authorized
        }
    }

    private var servicesStep: some View {
        card("point.3.connected.trianglepath.dotted", "Your services", "Checked live from this iPhone, now. A red one is asleep or needs Tailscale on; the rest still work.") {
            VStack(spacing: 0) {
                ForEach(origins, id: \.self) { o in
                    HStack {
                        Text(label(o))
                        Spacer()
                        switch reach[o] {
                        case nil: ProgressView()
                        case true?: Label("answers", systemImage: "checkmark.circle.fill").foregroundStyle(PLTone.good)
                        case false?: Label("not reached", systemImage: "xmark.circle").foregroundStyle(PLTone.bad)
                        }
                    }
                    .labelStyle(.titleAndIcon).font(Font.pl(.subheadline)).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 16).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack {
                Button("Check again") { Task { await check() } }.frame(minHeight: 44)
                Spacer()
                next("Continue") { step = .start }
            }
        }
        .task { await check() }
    }

    private var startStep: some View {
        card("checkmark.seal", name.isEmpty ? "You're set." : "You're set, \(name).", "Psyclaupse opens on what waits for you. With nothing waiting, it opens on Today: what changed and one older note back. Ask it anything from Ask.") {
            ForEach(["What is the state of things?", "What waits for me?", "What did the board make today?"], id: \.self) { p in
                Button { UIPasteboard.general.string = p; finish() } label: { Text(p).frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
                    .accessibilityHint("Copies the question and opens the app")
            }
            next("Start") { finish() }
        }
    }

    // MARK: parts

    private func card(_ symbol: String, _ title: String, _ text: String, note: String? = nil, @ViewBuilder _ actions: () -> some View) -> some View {
        VStack(spacing: PLSpace.margin) {
            Image(systemName: symbol).font(Font.pl(.largeTitle)).symbolRenderingMode(.hierarchical).foregroundStyle(PLTone.accent).accessibilityHidden(true)
            Text(title).plTitle(.largeTitle).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(text).plFont(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let note { Text(note).plFont(.footnote).foregroundStyle(.tertiary).multilineTextAlignment(.center) }
            actions()
        }
    }

    private func next(_ title: String, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(turn) { go() } } label: {
            Text(title).plFont(.headline).foregroundStyle(Color.white).padding(.horizontal, 28).frame(minHeight: 50).contentShape(Capsule())
        }
        .glassControl(tint: PLTone.accent)
    }

    private func permissionRow(_ symbol: String, _ title: String, _ why: String, _ state: Bool?, ask: @escaping () async -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 28).foregroundStyle(PLTone.accent)
            VStack(alignment: .leading, spacing: 2) { Text(title).plFont(.headline); Text(why).plFont(.footnote).foregroundStyle(.secondary) }
            Spacer()
            switch state {
            case true?: Image(systemName: "checkmark.circle.fill").foregroundStyle(PLTone.good).accessibilityLabel("Allowed")
            case false?: Button("Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.frame(minHeight: 44)
            case nil: Button("Allow") { Task { await ask() } }.frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var origins: [String] {
        let order = ["board", "call", "cron", "console", "os", "site"]
        let have = Set(model.config?.origins.keys.map { $0 } ?? [])
        return order.filter(have.contains)
    }

    private func label(_ o: String) -> String {
        ["board": "Psyclaupse board (PC)", "call": "PL Call (PC)", "cron": "The house worker", "console": "Console", "os": "pl-os", "site": "psychedluxuries.com"][o] ?? o
    }

    /// Reached = any HTTP answer, even an error page; not reached = no connection at all.
    private func check() async {
        reach = [:]
        guard let http = model.http else { return }
        await withTaskGroup(of: (String, Bool).self) { g in
            for o in origins {
                g.addTask {
                    do { _ = try await http.send(RequestPlan(origin: o, path: ""), timeout: 6, cache: false); return (o, true) }
                    catch HTTPClient.Failure.http(_) { return (o, true) }       // the server answered, with an error page
                    catch HTTPClient.Failure.unauthorized { return (o, true) }
                    catch { return (o, false) }   // no connection, or no usable address in the config (was shown green, review 12-16)
                }
            }
            for await (o, ok) in g { reach[o] = ok }
        }
    }

    private func finish() { withAnimation(.snappy) { done = true } }
}
