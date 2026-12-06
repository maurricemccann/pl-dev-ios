import SwiftUI
import WidgetKit

/// Everything the one extension offers, in three groups (a bundle's builder takes ten at a time):
/// the widgets, the Control Center controls, and the Live Activities.
@main
struct PLDevWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PLDevHomeWidgets().body
        PLDevControls().body
        PLDevLiveActivities().body
        PLDevMoreWidgets().body
        PLDevRefSetWidgets().body
    }
}

struct PLDevHomeWidgets: WidgetBundle {
    var body: some Widget {
        SnapshotWidget()
        StorefrontWidget()
        PracticeWidget()
        GlyphBotWidget()
        PaintWidget()
        PickWidget()
    }
}

struct PLDevControls: WidgetBundle {
    var body: some Widget {
        HomeControl()
        CaptureControl()
        CanvasControl()
        HouseControl()
        GlyphBotControl()
        BoardControl()
        MoodControl()
    }
}

struct PLDevLiveActivities: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivity()
        DropDayLiveActivity()
        WaitingLiveActivity()
        RehearsalLiveActivity()
        BuddyLiveActivity()
        SittingLiveActivity()
        RisingLiveActivity()
    }
}

/// The second group: the first is at the builder's ten (11-13).
struct PLDevMoreWidgets: WidgetBundle {
    var body: some Widget {
        RisingWidget()
        AppleActionsWidget()   // ComposerWidget dropped with the Composer section (his ruling 11-14)
    }
}
