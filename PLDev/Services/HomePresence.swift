import Contacts
import CoreLocation
import Observation

/// Home or away (his ask 11-30: "shouldn't PL DEV tell you whether I'm home or not"; then "It's not a button, I have one
/// location"). Nothing to tap: home comes from the Home address on his contact card, or else is learned on its own as the place the phone rests through his daytime sleep (he works
/// nights, sleeps about 6 AM to 3 PM), from the visits iOS already records. The spot stays on this iPhone. iOS wakes the app on
/// arriving or leaving, and one word ("home" or "away") goes to the house's private log (kind "presence"), which only the PC
/// session reads. No trail, no coordinates leave the phone.
@MainActor @Observable final class HomePresence {
    static let shared = HomePresence()

    private(set) var state: String   // "home", "away", or "" before the first word
    private(set) var note: String?   // what went wrong, said under the Settings row
    private(set) var isSet: Bool

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private var manager: CLLocationManager?   // made inside the late start, never during app launch
    @ObservationIgnored private let visits = VisitDelegate()
    @ObservationIgnored private var session: CLServiceSession?
    @ObservationIgnored private let watcher = HomeWatch()   // CLMonitor lives off the main actor (Build 493 still aborted there, signal 6)
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var started = false

    private init() {
        state = UserDefaults.standard.string(forKey: "pldev.home.state") ?? ""
        isSet = UserDefaults.standard.object(forKey: "pldev.home.lat") != nil
    }

    /// At every launch, also the background launch iOS makes for a visit, an arrival or a departure.
    /// Build 490 closed at launch on his phone (11-30, no log reached the server): each step is written down before it runs,
    /// so a crash inside one is reported on the next launch and the watch stays off for that build, and the app always opens.
    func start() {
        guard !started else { return }
        started = true
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        if d.string(forKey: "pldev.home.badBuild") == build { note = "The home watch is off on this build after a crash; a fix is coming."; return }
        if let last = d.string(forKey: "pldev.home.step"), last != "ok" {
            d.set(build, forKey: "pldev.home.badBuild"); d.removeObject(forKey: "pldev.home.step")
            note = "The home watch is off on this build after a crash at: \(last)."
            Task { await AppModel.shared.restoreIfNeeded(); _ = await AppModel.shared.debug.sendNow("presence-crash", "build \(build) died at \(last)") }
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(3))   // the first screen draws before anything here runs
            step("auth"); let manager = CLLocationManager(); self.manager = manager; manager.delegate = visits; manager.requestAlwaysAuthorization()   // asks once; visits and arrivals wake the app only with Always
            step("visits"); manager.startMonitoringVisits()
            step("session"); session = CLServiceSession(authorization: .always)
            if !isSet { step("contacts"); if let c = await Self.contactHome(), !isSet { setHome(c.latitude, c.longitude) } }
            await watch()
        }
    }

    private func step(_ name: String) { d.set(name, forKey: "pldev.home.step") }

    /// His card already holds Home (Apple Maps uses it; his word 11-30). iOS asks once; choosing Select Contacts and only his own
    /// card is enough. Used only when exactly one home address is visible, so another person's never becomes his.
    nonisolated static func contactHome() async -> CLLocationCoordinate2D? {
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { return nil }
        var homes: [CNPostalAddress] = []
        try? store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: [CNContactPostalAddressesKey as CNKeyDescriptor])) { c, _ in
            homes += c.postalAddresses.filter { $0.label == CNLabelHome }.map(\.value)
        }
        guard homes.count == 1 else { return nil }
        return try? await CLGeocoder().geocodePostalAddress(homes[0]).first?.location?.coordinate
    }

    /// Learn home again from the next daytime sleep.
    func forget() {
        for k in ["pldev.home.lat", "pldev.home.lon", "pldev.home.state", "pldev.home.sent", "pldev.home.maybeLat", "pldev.home.maybeLon"] { d.removeObject(forKey: k) }
        isSet = false; state = ""
        if watching { Task { await watcher.clear() } }
    }

    /// A finished visit of 4 hours or more, 3 or more of them inside 7 AM to 2 PM, is where he slept. The first one sets home;
    /// later, two sleeps in a row somewhere else move it (a move, not one night away).
    fileprivate func visited(lat: Double, lon: Double, from: Date, to: Date) {
        guard from != .distantPast, to != .distantFuture, to.timeIntervalSince(from) >= 4 * 3600,
              Self.sleepOverlap(from: from, to: to) >= 3 * 3600 else { return }
        let here = CLLocation(latitude: lat, longitude: lon)
        if !isSet { setHome(lat, lon); return }
        if here.distance(from: CLLocation(latitude: center.latitude, longitude: center.longitude)) < 300 {
            d.removeObject(forKey: "pldev.home.maybeLat"); return
        }
        if d.object(forKey: "pldev.home.maybeLat") != nil,
           here.distance(from: CLLocation(latitude: d.double(forKey: "pldev.home.maybeLat"), longitude: d.double(forKey: "pldev.home.maybeLon"))) < 300 {
            setHome(lat, lon); d.removeObject(forKey: "pldev.home.maybeLat")
        } else {
            d.set(lat, forKey: "pldev.home.maybeLat"); d.set(lon, forKey: "pldev.home.maybeLon")
        }
    }

    /// Seconds of the stay that fall between 7 AM and 2 PM local, summed over each day it covers.
    nonisolated static func sleepOverlap(from: Date, to: Date) -> TimeInterval {
        let cal = Calendar.current
        var total: TimeInterval = 0
        var day = cal.startOfDay(for: from)
        while day < to {
            if let a = cal.date(byAdding: .hour, value: 7, to: day), let b = cal.date(byAdding: .hour, value: 14, to: day) {
                total += max(0, min(b, to).timeIntervalSince(max(a, from)))
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return total
    }

    private func setHome(_ lat: Double, _ lon: Double) {
        d.set(lat, forKey: "pldev.home.lat"); d.set(lon, forKey: "pldev.home.lon")
        isSet = true
        if watching { Task { await watcher.place(lat: lat, lon: lon, replace: true) } }
    }

    private var center: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: d.double(forKey: "pldev.home.lat"), longitude: d.double(forKey: "pldev.home.lon"))
    }

    private func watch() async {
        let lat = d.double(forKey: "pldev.home.lat"), lon = d.double(forKey: "pldev.home.lon"), set = isSet
        step("monitor-open"); await watcher.open()
        step("monitor-place"); if set { await watcher.place(lat: lat, lon: lon, replace: false) }
        watching = true
        step("ok")
        await resend()
        await watcher.events { inside in await HomePresence.shared.report(inside ? "home" : "away") }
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

/// The one CLMonitor, driven only from here, never from the main actor: Builds 490 to 493 aborted (signal 6) at the monitor
/// step while it was created and used on the main actor, the Swift 6 isolation trap (11-30). Calls go in order from watch().
final class HomeWatch: @unchecked Sendable {
    // The name must be letters and digits only: "pldev-home" (with a hyphen) tripped an assertion inside CLMonitor.init and
    // aborted the app, signal 6, Builds 490 to 493 (Apple: "name can contain only alphanumeric characters"; same crash in
    // critterpass PR #105). One open, ever: the Task is made once, so a second caller awaits the same monitor instead of
    // opening the name twice, which also aborts (OpenHikes PR #512).
    private let lock = NSLock()
    private var opening: Task<CLMonitor, Never>?

    @discardableResult func open() async -> CLMonitor {
        let t = lock.withLock {
            if let opening { return opening }
            let made = Task { await CLMonitor("pldevhome") }
            opening = made
            return made
        }
        return await t.value
    }

    /// replace: false keeps a home iOS already holds; true moves it. Never removes a condition it does not hold.
    func place(lat: Double, lon: Double, replace: Bool) async {
        let m = await open()
        let has = await m.identifiers.contains("home")
        if has && !replace { return }
        if has { await m.remove("home") }
        await m.add(CLMonitor.CircularGeographicCondition(center: CLLocationCoordinate2D(latitude: lat, longitude: lon), radius: 150), identifier: "home", assuming: .unknown)
    }

    func clear() async {
        let m = await open()
        if await m.identifiers.contains("home") { await m.remove("home") }
    }

    func events(_ on: @escaping @Sendable (Bool) async -> Void) async {
        let m = await open()
        do {
            for try await event in await m.events {
                switch event.state {
                case .satisfied: await on(true)
                case .unsatisfied: await on(false)
                default: break
                }
            }
        } catch {}
    }
}

/// iOS hands visits to a delegate; this passes the plain numbers on to the main actor.
private final class VisitDelegate: NSObject, CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let lat = visit.coordinate.latitude, lon = visit.coordinate.longitude, from = visit.arrivalDate, to = visit.departureDate
        Task { @MainActor in HomePresence.shared.visited(lat: lat, lon: lon, from: from, to: to) }
    }
}
