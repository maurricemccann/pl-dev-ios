import CoreLocation
import Observation

/// Home or away (his ask 11-30: "shouldn't PL DEV tell you whether I'm home or not"). He marks home once in Settings; the spot
/// stays on this iPhone. iOS wakes the app on arriving or leaving, and one word ("home" or "away") goes to the house's private
/// log (kind "presence"), which only the PC session reads. No trail, no coordinates leave the phone.
@MainActor @Observable final class HomePresence {
    static let shared = HomePresence()

    private(set) var state: String   // "home", "away", or "" before the first word
    private(set) var note: String?   // what went wrong, said under the Settings row
    private(set) var marking = false
    private(set) var isSet: Bool

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var session: CLServiceSession?
    @ObservationIgnored private var monitor: CLMonitor?   // one per name, ever: Apple calls a second one a programmer error

    private init() {
        state = UserDefaults.standard.string(forKey: "pldev.home.state") ?? ""
        isSet = UserDefaults.standard.object(forKey: "pldev.home.lat") != nil
    }

    /// At every launch, also the background launch iOS makes for an arrival or a departure.
    func start() {
        guard isSet, monitor == nil else { return }
        session = CLServiceSession(authorization: .always)
        Task { await watch() }
        Task { await resend() }
    }

    /// "This is home": one fix where he stands, kept on the phone, then the watch moves to it.
    func markHere() async {
        note = nil; marking = true
        defer { marking = false }
        manager.requestWhenInUseAuthorization()
        let started = Date()
        var spot: CLLocationCoordinate2D?
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if update.authorizationDenied || update.authorizationDeniedGlobally {
                    note = "Location is off for PL DEV. Turn it on in the iPhone\u{2019}s Settings, then tap again."; return
                }
                if let loc = update.location, loc.horizontalAccuracy > 0, loc.horizontalAccuracy < 100 { spot = loc.coordinate; break }
                if Date().timeIntervalSince(started) > 30 { break }
            }
        } catch { note = "Could not read where you are: \(error.localizedDescription)"; return }
        guard let spot else { note = "No clear fix in 30 seconds. Step outside or near a window and tap again."; return }
        d.set(spot.latitude, forKey: "pldev.home.lat"); d.set(spot.longitude, forKey: "pldev.home.lon")
        isSet = true
        manager.requestAlwaysAuthorization()   // iOS wakes the app for arrivals only with Always
        if let monitor { await place(on: monitor) } else { start() }
    }

    func forget() {
        for k in ["pldev.home.lat", "pldev.home.lon", "pldev.home.state", "pldev.home.sent"] { d.removeObject(forKey: k) }
        isSet = false; state = ""
        if let monitor { Task { await monitor.remove("home") } }
        session = nil
    }

    private var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: d.double(forKey: "pldev.home.lat"), longitude: d.double(forKey: "pldev.home.lon"))
    }

    private func place(on monitor: CLMonitor) async {
        await monitor.remove("home")
        await monitor.add(CLMonitor.CircularGeographicCondition(center: center, radius: 150), identifier: "home", assuming: .unknown)
    }

    private func watch() async {
        let m = await CLMonitor("pldev-home")
        monitor = m
        if !(await m.identifiers.contains("home")) { await place(on: m) }
        do {
            for try await event in await m.events {
                switch event.state {
                case .satisfied: await report("home")
                case .unsatisfied: await report("away")
                default: break
                }
            }
        } catch { note = "The home watch stopped: \(error.localizedDescription)" }
    }

    private func report(_ word: String) async {
        state = word
        d.set(word, forKey: "pldev.home.state")
        await resend()
    }

    /// Sends the latest word unless the server already has it; a failure is retried at the next launch or change.
    private func resend() async {
        guard !state.isEmpty, d.string(forKey: "pldev.home.sent") != state else { return }
        await AppModel.shared.restoreIfNeeded()
        if await AppModel.shared.debug.sendNow("presence", state) { d.set(state, forKey: "pldev.home.sent") }
    }
}
