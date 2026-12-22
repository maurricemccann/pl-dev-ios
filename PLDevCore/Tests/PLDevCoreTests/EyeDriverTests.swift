import XCTest
@testable import PLDevCore

// The table below comes from the PC app's own motion rules (jarvis-os native/src/hud.rs, Orb::step, and eye_gpu.rs, EyeFrame::of) run over one
// fixed stretch of moods, and the PC app's test asserts the same rows. So the phone's eye and the PC's cannot drift apart unseen: a change to
// the motion on either side fails its test until the other side and this table follow. Frame i is at 1 + i / 60 seconds.
private let schedule: [(from: Int, mood: PsyMood, voice: Double)] = [
    (0, .idle, 0), (240, .listen, 0), (420, .think, 0), (600, .speak, 0.6), (780, .done, 0), (900, .ask, 0), (1020, .error, 0), (1140, .down, 0),
]

// frame, then the shader's twenty floats: centre x, centre y, radius, clock, amp, level, angle, fold, flush, blink, open, pupil, gaze x, gaze y,
// linear out, plate, tint r, tint g, tint b, padding
private let table: [(frame: Int, floats: [Float])] = [
    (0, [100.00000, 100.00000, 50.00000, 1.00000, 0.08960, 0.18000, 0.00000, 0.00000, 0.00000, 0.00000, 0.94880, 1.00000, 0.00000, 0.00000, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (60, [100.00000, 100.00000, 50.00000, 2.00000, 0.08960, 0.18000, 0.35000, 0.00000, 0.00000, 0.00000, 0.94880, 1.00000, 0.20739, -0.06408, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (155, [100.00000, 100.00000, 50.00000, 3.58333, 0.08960, 0.18000, 0.90417, 0.00000, 0.00000, 0.99886, 0.94880, 1.00000, 0.20739, -0.06408, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (157, [100.00000, 100.00000, 50.00000, 3.61667, 0.08960, 0.18000, 0.91583, 0.00000, 0.00000, 1.00000, 0.94880, 1.00000, 0.20739, -0.06408, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (300, [100.00000, 100.00000, 50.00000, 6.00000, 0.17655, 0.57523, 1.85769, 0.00000, 0.00000, 0.00000, 1.01204, 1.15843, -0.00000, -0.00000, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (500, [100.00000, 100.00000, 50.00000, 9.33333, 0.12543, 0.34285, 4.66954, 0.71568, 0.00000, 0.00000, 0.97486, 1.06022, 0.17000, 0.20000, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (700, [100.00000, 100.00000, 50.00000, 12.66667, 0.21908, 0.76856, 2.61607, 0.04805, 0.00000, 0.00000, 1.04297, 0.86809, -0.00000, 0.00000, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (850, [100.00000, 100.00000, 50.00000, 15.16667, 0.20438, 0.70173, 4.44150, 0.00074, 0.87770, 0.00000, 1.03228, 0.99939, -0.00000, 0.00000, 0.00000, 1.00000, 1.00000, 1.00000, 1.00000, 0.00000]),
    (1000, [100.00000, 100.00000, 50.00000, 17.66667, 0.17117, 0.55078, 5.94305, 0.00001, 0.00466, 0.00000, 1.00812, 1.00000, -0.00000, 0.00000, 0.00000, 1.00000, 0.99505, 0.86973, 0.82984, 0.00000]),
    (1100, [100.00000, 100.00000, 50.00000, 19.33333, 0.11681, 0.30368, 0.24273, 0.00000, 0.00003, 0.00000, 0.96859, 1.00000, -0.22909, 0.10101, 0.00000, 1.00000, 1.11267, 0.51130, 0.90674, 0.00000]),
    (1190, [100.00000, 100.00000, 50.00000, 20.83333, 0.05464, 0.02110, 0.43252, 0.00000, 0.00000, 0.00000, 0.92338, 1.00000, -0.00000, 0.00000, 0.00000, 1.00000, 0.58707, 0.64436, 1.40948, 0.00000]),
]

final class EyeDriverTests: XCTestCase {
    func testMatchesThePCEyeFrameForFrame() {
        var eye = EyeDriver()
        var seen = 0
        for i in 0...1190 {
            var mood = PsyMood.idle
            var voice = 0.0
            for s in schedule where i >= s.from {
                mood = s.mood
                voice = s.voice
            }
            eye.step(mood, at: 1.0 + Double(i) / 60.0, voice: voice)
            guard let row = table.first(where: { $0.frame == i }) else { continue }
            let got = eye.floats(centerX: 100, centerY: 100, radius: 50, plate: 1)
            XCTAssertEqual(got.count, 20)
            for (n, pair) in zip(got, row.floats).enumerated() {
                XCTAssertEqual(pair.0, pair.1, accuracy: 0.002, "frame \(i), float \(n)")
            }
            seen += 1
        }
        XCTAssertEqual(seen, table.count)
    }

    func testTheFirstFrameMovesNothing() {
        var eye = EyeDriver()
        eye.step(.done, at: 5, voice: 0)
        XCTAssertEqual(eye.level, 0.18)
        XCTAssertEqual(eye.flush, 0)
        XCTAssertEqual(eye.tint, SIMD3<Float>(1, 1, 1))
    }

    func testStillGoesStraightToTheMoodsLook() {
        var eye = EyeDriver()
        eye.step(.think, at: 3, voice: 0, still: true)
        XCTAssertEqual(eye.level, 0.4, accuracy: 1e-6)
        XCTAssertEqual(eye.fold, 0.8, accuracy: 1e-6)
        XCTAssertEqual(eye.gaze.x, -0.17, accuracy: 1e-6)
        XCTAssertEqual(eye.gaze.y, 0.2, accuracy: 1e-6)
        XCTAssertEqual(eye.pupil, 1.06, accuracy: 1e-6)
        XCTAssertEqual(eye.blink, 0)
        XCTAssertEqual(eye.t, 0)
        eye.step(.ask, at: 3.5, voice: 0, still: true)
        XCTAssertEqual(eye.tint.y, 146.0 / 168.0, accuracy: 1e-6)
        XCTAssertEqual(eye.gaze, SIMD2<Float>(0, 0))
        XCTAssertEqual(eye.fold, 0, accuracy: 1e-6)
    }

    func testBlinksEveryFewSeconds() {
        var eye = EyeDriver()
        var shutAt: [Double] = []
        var wasShut = false
        for i in 0..<3600 {
            let now = Double(i) / 60.0
            eye.step(.idle, at: now, voice: 0)
            let shut = eye.blink == 1
            if shut && !wasShut { shutAt.append(now) }
            wasShut = shut
        }
        // one minute at rest: the first blink comes 2.5 s in, then one every 2.9 to 7.5 s
        XCTAssertGreaterThan(shutAt.count, 7)
        XCTAssertLessThan(shutAt.count, 22)
        XCTAssertEqual(shutAt.first ?? 0, 2.6, accuracy: 0.03)
        for (a, b) in zip(shutAt, shutAt.dropFirst()) {
            XCTAssertGreaterThan(b - a, 2.6)
            XCTAssertLessThan(b - a, 7.8)
        }
    }

    func testThePupilOpensToListenAndNarrowsToSpeak() {
        var eye = EyeDriver()
        for i in 0..<180 { eye.step(.listen, at: Double(i) / 60.0, voice: 0) }
        XCTAssertEqual(eye.pupil, 1.16, accuracy: 0.005)
        XCTAssertEqual(eye.gaze, SIMD2<Float>(0, 0))
        for i in 180..<360 { eye.step(.speak, at: Double(i) / 60.0, voice: 1) }
        XCTAssertEqual(eye.pupil, 0.82, accuracy: 0.005)
        XCTAssertEqual(eye.level, 0.95, accuracy: 0.005)
    }

    func testAtRestItGlancesButNeverFar() {
        var eye = EyeDriver()
        var looks = Set<Float>()
        for i in 0..<3600 {
            eye.step(.idle, at: Double(i) / 60.0, voice: 0)
            XCTAssertLessThanOrEqual(abs(eye.gaze.x), 0.311)
            XCTAssertLessThanOrEqual(abs(eye.gaze.y), 0.151)
            if i % 60 == 59 { looks.insert((eye.gaze.x * 100).rounded()) }
        }
        XCTAssertGreaterThan(looks.count, 5)
    }

    func testAWildClockNeverStopsTheApp() {
        var eye = EyeDriver()
        for now in [Double.nan, Double.infinity, -5, 1e300, 820_000_000] {
            eye.step(.idle, at: now, voice: Double.nan)
            eye.step(.think, at: now, voice: 9)
        }
        XCTAssertTrue(eye.floats(centerX: 0, centerY: 0, radius: 1, plate: 0).allSatisfy { $0.isFinite })
    }

    func testTheScatterIsThePCs() {
        // whole-number maths, so these are exact: the PC's h() gives 8345, 2864, 8579, 4840, 17 and 8084 ten-thousandths
        XCTAssertEqual(EyeDriver.h(7, 1), 0.8345)
        XCTAssertEqual(EyeDriver.h(7, 2), 0.2864)
        XCTAssertEqual(EyeDriver.h(7, 3), 0.8579)
        XCTAssertEqual(EyeDriver.h(0, 9), 0.4840)
        XCTAssertEqual(EyeDriver.h(4_000_000_000, 9), 0.0017)
        XCTAssertEqual(EyeDriver.h(123_456, 1), 0.8084)
        XCTAssertEqual(EyeDriver.whole(-1), 0)
        XCTAssertEqual(EyeDriver.whole(7.9), 7)
        XCTAssertEqual(EyeDriver.whole(1e12), UInt32.max)
    }

    func testTheBlinkShutsFastHoldsAndOpensSlower() {
        XCTAssertEqual(EyeDriver.blinkShape(-0.1), 0)
        XCTAssertEqual(EyeDriver.blinkShape(0.0425), 0.5, accuracy: 1e-4)
        XCTAssertEqual(EyeDriver.blinkShape(0.1), 1)
        XCTAssertEqual(EyeDriver.blinkShape(0.205), 0.5, accuracy: 1e-4)
        XCTAssertEqual(EyeDriver.blinkShape(0.3), 0)
    }
}
