import RealityKit
import CoreGraphics
import Foundation

/// PL World's error log (his ask 11-18: "a debug mode so I can just have it read all errors and I can send it to you").
/// Every load that used to fail silently (`try?`) goes through here and leaves one line in the app's debug log
/// (Settings > Log, sent to his own server log when Debug is on), naming what failed and why.
enum PLWLog {   // not main-actor: mesh builders call it off the main thread; only the log write hops to it
    static func note(_ s: String) { trace(s); Task { @MainActor in AppModel.shared.debug.note("plworld", s) } }
    /// Simulator only: every line also goes to Documents/plw-trace.txt, which the screens run copies out (the simulator's own log is redacted, S367).
    nonisolated(unsafe) static var toFile = false   // his phone writes the file too, only while a picture tour runs (PLWLaunch.tour)
    static func trace(_ s: String) {
        #if !targetEnvironment(simulator)
        guard toFile else { return }
        #endif
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("plw-trace.txt")
        let line = Data("\(Date().timeIntervalSince1970) \(s)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: line) } else { try? line.write(to: url) }
    }
    static func fail(_ what: String, _ error: Error) { note("FAILED \(what): \(String(describing: error))") }

    nonisolated(nonsending) static func texture(image: CGImage, options: TextureResource.CreateOptions, _ what: String = "texture") async -> TextureResource? {
        do { return try await TextureResource(image: image, options: options) } catch { fail(what, error); return nil }
    }
    nonisolated(nonsending) static func texture(contentsOf url: URL, options: TextureResource.CreateOptions) async -> TextureResource? {
        do { return try await TextureResource(contentsOf: url, options: options) } catch { fail("texture \(url.lastPathComponent)", error); return nil }
    }
    nonisolated(nonsending) static func staticMesh(from m: MeshResource) async -> ShapeResource? {
        do { return try await ShapeResource.generateStaticMesh(from: m) } catch { fail("collision shape", error); return nil }
    }
    nonisolated(nonsending) static func entity(contentsOf url: URL) async -> Entity? {
        do { return try await Entity(contentsOf: url) } catch { fail("model \(url.lastPathComponent)", error); return nil }
    }
}
