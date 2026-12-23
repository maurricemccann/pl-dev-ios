import SwiftUI

extension EnvironmentValues {
    /// True inside a window on the display (DeskContent sets it).
    @Entry var onDesk = false
}

/// SwiftUI's Menu, for the whole app: a name of our own wins over the system's, so every `Menu` in PL DEV is this one.
/// On the phone it is the system menu, unchanged. On the display iOS draws a menu above the desktop, outside its turn and out of the
/// trackpad's reach (his pictures 12-22: right way up on a desktop that hangs upside down, and three clicks with "no answer"). There the
/// same rows open as a sheet, which the desktop already turns, places in the window (DeskStage.fitSheets) and can press.
struct Menu<Label: View, Content: View>: View {
    @Environment(\.onDesk) private var onDesk
    @State private var open = false
    @State private var chosen: (() -> Void)?
    private let content: Content
    private let label: Label

    init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content()
        self.label = label()
    }

    var body: some View {
        if onDesk {
            Button { open = true } label: { label }
                .sheet(isPresented: $open, onDismiss: { chosen?(); chosen = nil }) {
                    NavigationStack {
                        List { content }
                            .buttonStyle(DeskMenuRow { act in chosen = act; open = false })
                            .pickerStyle(.inline)   // a picker's choices as rows with the tick: its own menu would have the same trouble
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { open = false } } }
                    }
                }
        } else {
            SwiftUI.Menu { content } label: { label }
        }
    }
}

extension Menu where Label == Text {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content) { Text(title) }
    }
}

/// A menu's button as a row of that sheet. The sheet closes first and the action runs after it is gone, because one screen cannot open
/// while another is closing.
private struct DeskMenuRow: PrimitiveButtonStyle {
    let pick: (@escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) { pick { configuration.trigger() } } label: {
            configuration.label.frame(maxWidth: .infinity, minHeight: PLMetric.touch, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)   // keeps the red of a row that deletes
    }
}

extension View {
    /// Every `.pickerStyle(.menu)` in PL DEV lands here, because a plain function wins over the system's generic one. A menu picker opens the
    /// same system menu as above, so on the display it pushes its choices as a page of the window instead.
    func pickerStyle(_ style: MenuPickerStyle) -> some View { modifier(DeskPicker()) }

    /// The system's own function, reached through a generic so it is not the one above again.
    fileprivate func systemPicker<S: PickerStyle>(_ style: S) -> some View { pickerStyle(style) }
}

private struct DeskPicker: ViewModifier {
    @Environment(\.onDesk) private var onDesk

    func body(content: Content) -> some View {
        if onDesk { content.systemPicker(.navigationLink) } else { content.systemPicker(.menu) }
    }
}
