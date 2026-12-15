import SwiftUI
import UIKit

// Real touches at the desktop pointer (his asks 12-14: "Every single app should work", "the Linux desktop mode is also crucial").
// The display takes no touches, so PL DEV makes its own and hands them to its own window: a tap, a drag, a drawing stroke,
// a swipe and a long press then work in every screen exactly as they do under a finger. These are not public calls. They act
// only inside this app. If a later iOS drops them, `ready` is false and the desktop falls back to pressing buttons.
@MainActor enum DeskTouch {
    private typealias MakeHand = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Bool, Bool, UInt32) -> Unmanaged<AnyObject>?
    private typealias MakeFinger = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Bool, Bool, UInt32) -> Unmanaged<AnyObject>?
    private typealias Append = @convention(c) (AnyObject, AnyObject, UInt32) -> Void
    private typealias SetInt = @convention(c) (AnyObject, UInt32, Int) -> Void
    private typealias Target = @convention(c) (AnyObject, UInt32, Bool, Bool, CFString?, CFTimeInterval, Float) -> Void

    private static func symbol<T>(_ library: String, _ name: String, _ type: T.Type) -> T? {
        guard let lib = dlopen(library, RTLD_NOW), let s = dlsym(lib, name) else { return nil }
        return unsafeBitCast(s, to: T.self)
    }
    private static let iokit = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let hand = symbol(iokit, "IOHIDEventCreateDigitizerEvent", MakeHand.self)
    private static let finger = symbol(iokit, "IOHIDEventCreateDigitizerFingerEvent", MakeFinger.self)
    private static let append = symbol(iokit, "IOHIDEventAppendEvent", Append.self)
    private static let setInt = symbol(iokit, "IOHIDEventSetIntegerValue", SetInt.self)
    private static let aim = symbol("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", "BKSHIDEventSetDigitizerInfo", Target.self)
    private static let enqueue = NSSelectorFromString("_enqueueHIDEvent:")

    static var ready: Bool { hand != nil && finger != nil && append != nil && setInt != nil && aim != nil && UIApplication.shared.responds(to: enqueue) }

    enum Phase { case down, move, up }

    /// Touch events the desktop's window has received: if this does not rise after a send, touches do not land on this iOS.
    static var landed = 0
    /// Until this moment the preview window lets a touch in: ours. A real finger on the preview is passed through as before.
    static var expectUntil = Date.distantPast

    /// Sends one stage of a finger at `point`, given in the desktop's own drawing (which may be turned or enlarged on the display).
    @discardableResult static func send(_ phase: Phase, at point: CGPoint, in canvas: UIView) -> Bool {
        guard ready, let hand, let finger, let append, let setInt, let aim, let window = canvas.window, window.responds(to: NSSelectorFromString("_contextId")),
              let context = window.value(forKey: "_contextId") as? NSNumber else { return false }
        let p = window.convert(canvas.convert(point, to: nil), to: window.screen.coordinateSpace)
        let time = mach_absolute_time()
        let touching = phase != .up
        let mask: UInt32 = phase == .move ? 4 : 3   // position, or range and touch
        guard let h = hand(kCFAllocatorDefault, time, 3, 0, 0, mask, 0, 0, 0, 0, 0, 0, false, touching, 0)?.takeRetainedValue(),
              let f = finger(kCFAllocatorDefault, time, 1, 2, mask, p.x, p.y, 0, 0, 0, touching, touching, 0)?.takeRetainedValue() else { return false }
        setInt(h, 0x000B0019, 1)   // the digitizer is part of a display
        append(h, f, 0)
        aim(h, context.uint32Value, false, false, nil, 0, 0)
        if phase == .down { expectUntil = Date().addingTimeInterval(0.4) }
        UIApplication.shared.perform(enqueue, with: h)
        return true
    }

    /// The text box under a point, if there is one: typing on the phone goes into it.
    static func textInput(at point: CGPoint, in canvas: UIView) -> UIView? {
        var view = canvas.window?.hitTest(canvas.convert(point, to: nil), with: nil) ?? canvas.hitTest(point, with: nil)
        while let v = view {
            if v is UITextField || v is UITextView { return v }
            view = v.superview
        }
        return nil
    }

    /// Puts words into a box the way typing would, so the screen that owns it sees the change.
    static func type(_ text: String, into view: UIView) -> Bool {
        if let field = view as? UITextField {
            field.text = (field.text ?? "") + text
            field.sendActions(for: .editingChanged)
            return true
        }
        if let box = view as? UITextView, box.isEditable {
            box.text += text
            box.delegate?.textViewDidChange?(box)
            return true
        }
        return false
    }

    static func delete(from view: UIView) {
        if let field = view as? UITextField { field.text = String((field.text ?? "").dropLast()); field.sendActions(for: .editingChanged) }
        if let box = view as? UITextView, box.isEditable { box.text = String(box.text.dropLast()); box.delegate?.textViewDidChange?(box) }
    }

    static func submit(_ view: UIView) {
        if let field = view as? UITextField {
            _ = field.delegate?.textFieldShouldReturn?(field)
            field.sendActions(for: .editingDidEndOnExit)
        } else {
            _ = type("\n", into: view)
        }
    }
}
