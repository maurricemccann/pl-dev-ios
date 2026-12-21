import LocalAuthentication
import SwiftUI
import UIKit

// The desktop's Settings app and its Passwords app (his asks 12-14: "it should have its own settings program",
// "a password saver"). Settings holds the desktop's own choices and each app's own page (the gear in a window's title
// bar opens that app's page). Passwords keeps its list in the phone's Keychain and opens with Face ID or the passcode.

// MARK: Passwords

struct DeskSecret: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var user: String
    var secret: String
}

@MainActor @Observable final class DeskVault {
    static let shared = DeskVault()
    private static let account = "desktop.vault"

    var open = false
    var entries: [DeskSecret] = []
    var draft = ["", "", ""]       // name, user name, password
    var field = 0                  // which box the phone's typing goes to
    var shown: UUID?               // the one password being shown
    var said: String?
    @ObservationIgnored private var idle: Task<Void, Never>?

    static let fields = ["Name", "User name", "Password"]

    /// Face ID, Touch ID or the phone's passcode, asked on the phone. A phone with no passcode has nothing to check.
    func unlock() async {
        said = nil
        var passed = true
        #if targetEnvironment(simulator)
        let asks = false   // picture runs have nobody to answer
        #else
        let asks = true
        #endif
        let context = LAContext()
        var problem: NSError?
        if asks, context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) {
            passed = await withCheckedContinuation { continuation in
                context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open Passwords on the desktop") { ok, _ in
                    continuation.resume(returning: ok)
                }
            }
        }
        guard passed else { said = "Not opened. Look at your phone and try again."; return }
        if let data = KeyStore.load(account: Self.account) {
            guard let list = try? JSONDecoder().decode([DeskSecret].self, from: data) else {
                said = "The saved list could not be read, so it was left alone and nothing was opened."   // never opened empty: a save would write over it
                return
            }
            entries = list
        } else {
            entries = []
        }
        open = true
        touch()
    }

    func lock() {
        open = false; entries = []; draft = ["", "", ""]; shown = nil; field = 0
        idle?.cancel(); idle = nil
    }

    /// Any use restarts the clock: 5 minutes with no use locks it.
    func touch() {
        idle?.cancel()
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled else { return }
            self?.lock()
            DesktopState.shared.addNote("Passwords locked after 5 minutes.")
        }
    }

    func insert(_ text: String) { draft[field] += text; touch() }
    func backspace() { draft[field] = String(draft[field].dropLast()); touch() }

    func add() {
        touch()
        let name = draft[0].trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !draft[2].isEmpty else { said = "A name and a password are needed. Click a box, then type on your phone."; return }
        var next = entries
        next.append(DeskSecret(name: name, user: draft[1], secret: draft[2]))
        if save(next) { draft = ["", "", ""]; field = 0; said = "Saved \(name)." }
    }

    func remove(_ id: UUID) {
        touch()
        _ = save(entries.filter { $0.id != id })
    }

    /// Copies one password to the phone's clipboard, where it stays for 60 seconds.
    func copy(_ entry: DeskSecret) {
        touch()
        UIPasteboard.general.setItems([["public.utf8-plain-text": entry.secret]], options: [.expirationDate: Date().addingTimeInterval(60), .localOnly: true])
        said = "Copied \(entry.name). It leaves the clipboard in 60 seconds."
    }

    private func save(_ list: [DeskSecret]) -> Bool {
        do {
            try KeyStore.save(JSONEncoder().encode(list), account: Self.account)
            entries = list
            return true
        } catch {
            said = "The Keychain refused the change. Nothing was changed."
            return false
        }
    }
}

struct DeskKeys: View {
    private var vault: DeskVault { DeskVault.shared }

    var body: some View {
        if vault.open { list } else { locked }
    }

    private var locked: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock").font(Font.pl(.largeTitle)).foregroundStyle(PLTone.accent)
            Text("Passwords are locked.").font(Font.pl(.headline))
            Button { Task { await vault.unlock() } } label: { Label("Unlock with your phone", systemImage: "faceid").frame(minHeight: PLMetric.touch) }
                .buttonStyle(.borderedProminent)
            Text(vault.said ?? "Your phone asks for Face ID or its passcode. The list is kept in this phone's Keychain and is not sent anywhere.")
                .font(Font.pl(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Passwords").font(Font.pl(.headline))
                Spacer()
                Button { vault.lock() } label: { Label("Lock", systemImage: "lock").frame(minHeight: 36) }.buttonStyle(.bordered)
            }
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    Button { vault.field = i; vault.touch() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DeskVault.fields[i]).font(Font.pl(.caption)).foregroundStyle(.secondary)
                            Text(boxText(i)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(8).frame(minHeight: 48)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(vault.field == i ? PLTone.accent : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(DeskVault.fields[i]) box" + (vault.field == i ? ", typing goes here" : ""))
                }
                Button("Save") { vault.add() }.buttonStyle(.borderedProminent).frame(minHeight: PLMetric.touch)
            }
            Text(vault.said ?? "Click a box, type on your phone and tap Type. Enter on the phone saves.")
                .font(Font.pl(.footnote)).foregroundStyle(.secondary)
            if vault.entries.isEmpty {
                Text("Nothing saved yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(vault.entries) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name).lineLimit(1)
                            Text(entry.user.isEmpty ? " " : entry.user).font(Font.pl(.footnote)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(vault.shown == entry.id ? entry.secret : "••••••••").font(.body.monospaced()).lineLimit(1)
                        Button(vault.shown == entry.id ? "Hide" : "Show") { vault.shown = vault.shown == entry.id ? nil : entry.id; vault.touch() }
                        Button("Copy") { vault.copy(entry) }
                        Button("Remove", role: .destructive) { vault.remove(entry.id) }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: PLMetric.touch)
                }
            }
        }
        .padding(14)
    }

    private func boxText(_ i: Int) -> String {
        let text = vault.draft[i]
        if text.isEmpty { return " " }
        return i == 2 ? String(repeating: "•", count: text.count) : text
    }
}

// MARK: Settings

struct DeskSettings: View {
    private var state: DesktopState { DesktopState.shared }
    @State private var r1Password = ""
    @State private var r1Saved = false

    var body: some View {
        if let id = state.settingsFor, let item = state.app(id) { appPage(item) } else { home }
    }

    private func check(_ title: String, _ on: Bool, _ flip: @escaping () -> Void) -> some View {
        Button(action: flip) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? PLTone.accent : Color.secondary)
            }
            .frame(minHeight: PLMetric.touch)
        }
        .accessibilityValue(on ? "On" : "Off")
    }

    private func change(_ edit: (inout DeskPrefs) -> Void) {
        edit(&state.prefs)
        state.prefs.save()
    }

    private var home: some View {
        Form {
            Section("Desktop") {
                check("Apps open in wide windows", state.prefs.wide) { change { $0.wide.toggle() } }
                check("Clock and Needs you cards", state.prefs.cards) { change { $0.cards.toggle() } }
                check("Icons on the desktop", state.prefs.icons) { change { $0.icons.toggle() } }
            }
            if !state.previewing {
                Section {
                    ForEach([("Normal", 0), ("Upside down", 180), ("Turned left", 270), ("Turned right", 90)], id: \.1) { name, turn in
                        check(name, state.prefs.rotation == turn) { state.perform("turn:\(turn)") }
                    }
                } header: { Text("Display: which way up") } footer: { Text("For a display that hangs upside down or stands on its side. The same switch is in the tray and on your phone.") }
                Section {
                    ForEach([("Normal", 1.0), ("Larger", 1.25), ("Large", 1.5), ("Largest", 2.0)], id: \.1) { name, zoom in
                        check(name, state.prefs.zoom == zoom) { state.perform("zoom:\(zoom)") }
                    }
                } header: { Text("Display: size of everything") } footer: { Text(state.displayLine) }
            }
            Section {
                check("Mirror the phone instead of the desktop", state.prefs.mirror == true) { change { $0.mirror = !($0.mirror ?? false) } }
            } header: { Text("Display: desktop or mirror") } footer: { Text("Takes effect the next time you plug the display in. To come back: open PL Desktop on the phone, then Settings, and untick this.") }
            Section("Background") {
                check("House background", state.prefs.wallpaper == nil) { state.setWallpaper(nil) }
                Button("Pick a picture in Files") { state.show("files") }.frame(minHeight: PLMetric.touch)
                if let name = state.prefs.wallpaper { Text("Showing \(name)").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
            }
            Section {
                ForEach(DesktopState.layouts, id: \.self) { name in
                    check(name, (state.prefs.layout ?? "US") == name) { change { $0.layout = name == "US" ? nil : name } }
                }
            } header: { Text("Keyboard layout") } footer: { Text("For a keyboard joined to the phone. The right Alt key makes a key's third character, such as @ and the euro sign.") }
            Section {
                check("Keep an app's sheets inside its window", state.prefs.loose != true) { change { $0.loose = $0.loose == true ? nil : true } }
            } footer: { Text("Untick this if a sheet or an alert comes out in the wrong place.") }
            Section("Pointer") {
                ForEach([("Slow", 1.8), ("Normal", 3.2), ("Fast", 5.0)], id: \.0) { name, value in
                    check(name, state.prefs.speed == value) { change { $0.speed = value } }
                }
            }
            Section {
                Text(state.r1Address.isEmpty ? "No address yet. Load the config that names it, or type it in PL Desktop on your phone and tap Set R1."
                     : (AppModel.shared.config?.desktop?.r1 ?? "").isEmpty ? "Address typed on this phone." : "Address read from your config.")
                    .font(Font.pl(.footnote)).foregroundStyle(.secondary)
                SecureField("Linux screen password", text: $r1Password).textContentType(.password).frame(minHeight: 36)
                Button(r1Saved ? "Saved on this phone" : "Save the password on this phone") {
                    do {
                        if r1Password.isEmpty { KeyStore.delete(account: DeskR1.passwordAccount) }
                        else { try KeyStore.save(Data(r1Password.utf8), account: DeskR1.passwordAccount) }
                        r1Saved = true; r1Password = ""
                    } catch { r1Saved = false; state.note("R1 password not saved: \(error.localizedDescription)") }
                }
                .frame(minHeight: PLMetric.touch)
                Text(DeskR1.password.isEmpty ? "No password kept. The Linux window will ask for it each time." : "A password is kept. The Linux window signs in by itself. Save an empty box to forget it.")
                    .font(Font.pl(.footnote)).foregroundStyle(.secondary)
                Button("Open the R1 Linux desktop") { state.show("r1") }.frame(minHeight: PLMetric.touch)
            } header: { Text("R1 Linux") }
            Section {
                ForEach(state.apps) { item in
                    check(item.title, state.prefs.pins.contains(item.id)) {
                        change { p in
                            if let i = p.pins.firstIndex(of: item.id) { p.pins.remove(at: i) } else { p.pins.append(item.id) }
                        }
                    }
                }
            } header: { Text("In the dock and on the desktop") }
            Section("Each app's own settings") {
                ForEach(state.apps) { item in
                    Button { state.settingsFor = item.id } label: {
                        HStack {
                            Image(systemName: item.symbol).foregroundStyle(PLTone.accent).frame(width: 28)
                            Text(item.title)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 36)
                    }
                }
            }
            Section {
                ForEach(DesktopState.shortcuts, id: \.0) { keys, what in
                    HStack { Text(what); Spacer(); Text(keys).foregroundStyle(.secondary).monospaced() }.font(.pl(size: 14))
                }
            } header: { Text("Keyboard shortcuts") } footer: { Text("For a keyboard joined to the phone. Arrow up and down scroll the window in front.") }
            Section("This desktop") {
                Button("Take pictures of every screen and app") { Task { await state.runTours() } }
                Text("About four minutes. Pictures go to Files, desk-shots. Leave the pointer alone while it runs.").font(Font.pl(.footnote)).foregroundStyle(.secondary)
                Text(state.displayLine)
                Text(state.touchWorks ? "Clicks arrive as real touches, so every screen works as it does under a finger."
                     : "This iOS does not take sent touches. Clicks press buttons and links; drags inside an app do not work.")
                Text("Mouse: \(state.mice) · keyboard: \(state.keyboard ? "yes" : "no")")
                ForEach(Array(state.log.prefix(6).enumerated()), id: \.offset) { _, line in
                    Text(line).foregroundStyle(.secondary)
                }
            }
            .font(Font.pl(.footnote))
        }
    }

    private func appPage(_ item: DeskApp) -> some View {
        Form {
            Section {
                Button { state.settingsFor = nil } label: { Label("All settings", systemImage: "chevron.left").frame(minHeight: 36) }
                Button("Open \(item.title)") { state.show(item.id) }.frame(minHeight: 36)
                check("In the dock and on the desktop", state.prefs.pins.contains(item.id)) {
                    change { p in
                        if let i = p.pins.firstIndex(of: item.id) { p.pins.remove(at: i) } else { p.pins.append(item.id) }
                    }
                }
            } header: { Text(item.title) }
            if let rows = SectionRegistry.section(item.id)?.settingsRows(model: AppModel.shared) {
                Section("\(item.title) settings") { rows }
            } else {
                Section { Text(note(item.id)).font(Font.pl(.footnote)).foregroundStyle(.secondary) }
            }
        }
    }

    private func note(_ id: String) -> String {
        switch id {
        case "web": return "Browser asks sites for their wide, computer layout. The + in its bar opens another Browser window."
        case "files": return "Files shows the PL DEV folder on this phone. Add files from PL Desktop on your phone."
        case "keys": return "Passwords locks when its window closes and after 5 minutes without use."
        case "r1": return "The R1's address comes from your config."
        case "settings": return "This is Settings."
        default: return "This app has no settings of its own."
        }
    }
}
