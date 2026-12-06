import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button controls for the apps he reaches for most (the PL remix, full Apple capability).
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.capture") {
            ControlWidgetButton(action: OpenSectionIntent(section: "capture")) { Label("Capture", systemImage: "tray.and.arrow.down") }
        }
        .displayName("Capture").description("Opens Capture, ready for a note or a photo.")
    }
}

struct CanvasControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.canvas") {
            ControlWidgetButton(action: OpenSectionIntent(section: "paint")) { Label("Paint", systemImage: "paintbrush.pointed.fill") }
        }
        .displayName("PL Paint").description("Opens PL Paint.")
    }
}

struct HouseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.house") {
            ControlWidgetButton(action: OpenSectionIntent(section: "house")) { Label("PLOS", systemImage: "house.fill") }
        }
        .displayName("PLOS").description("Opens the console: the shift, approvals, the house.")
    }
}

struct BoardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.board") {
            ControlWidgetButton(action: OpenBoardIntent()) { Label("Board", systemImage: "hand.raised") }
        }
        .displayName("The Board").description("Opens what waits for your tap and what ran.")
    }
}

struct GlyphBotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.glyphbot") {
            ControlWidgetButton(action: OpenSectionIntent(section: "glyphbot")) { Label("GlyphBot", systemImage: "bubble.left.and.text.bubble.right") }
        }
        .displayName("GlyphBot").description("Opens GlyphBot to ask or to sit.")
    }
}

/// Mood (his "add a slider for the mood", S365): Control Center has only buttons and toggles (Apple's control templates,
/// read 12-05), so this opens Home, where the Rising slider waits.
struct MoodControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.psychedluxuries.dev.control.mood") {
            ControlWidgetButton(action: OpenSectionIntent(section: "home")) { Label("Mood", systemImage: "slider.horizontal.below.sun.max") }
        }
        .displayName("Mood").description("Opens the mood slider on Home.")
    }
}
