import SwiftUI

/// His book, The Curve Who: the eleven plates the pages come from, on the chapter cards, in the pause menu and as the ending.
enum PLWBook {
    static func plate(_ page: Int) -> UIImage? {
        let n = String(format: "plw-plate-%02d", page)
        guard let u = Bundle.main.url(forResource: n, withExtension: "jpg") ?? Bundle.main.url(forResource: n, withExtension: "jpg", subdirectory: "PLWorld/Book") else { return nil }
        return UIImage(contentsOfFile: u.path)
    }
    static func plateURL(_ page: Int) -> URL? {
        let n = String(format: "plw-plate-%02d", page)
        return Bundle.main.url(forResource: n, withExtension: "jpg") ?? Bundle.main.url(forResource: n, withExtension: "jpg", subdirectory: "PLWorld/Book")
    }
    /// His glyph as it stands in the world (the key pictures the rooms bundle, named by page), or nil when none is bundled.
    static func glyphArt(_ g: PLWGlyph) -> UIImage? {
        for p in 1...11 { if let u = Bundle.main.url(forResource: "plw-p\(p)-key-\(g.rawValue)", withExtension: "png") { return UIImage(contentsOfFile: u.path) } }
        return nil
    }
    static func hand(_ size: CGFloat) -> Font { .custom("MaurriceMccannPsychedHandw-Rg", size: size) }
    static let plateTime = 2.2, closeTime = 7.0
    static var endingTime: Double { plateTime * 11 + closeTime }
}

struct PLWPlate: View {
    let page: Int
    var body: some View {
        if let i = PLWBook.plate(page) {
            Image(uiImage: i).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Page \(page) of The Curve Who")
        }
    }
}

/// The ending: every plate in order, then the close. Skip is always there.
struct PLWEnding: View {
    let skip: () -> Void
    @State private var page = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if page <= 11 {
                VStack(spacing: 16) {
                    PLWPlate(page: page)
                    Text(PLWArea(rawValue: page)?.title ?? "").font(PLWBook.hand(40))
                }
                .id(page).transition(.opacity)
            } else {
                VStack(spacing: 18) {
                    Text("your dream + you = complete").font(PLWBook.hand(44))
                    Text("The journey is complete for now.").font(.system(.title3, design: .serif))
                    Text("The Curve Who\nstory, drawings and world by M. McCann").font(.footnote).opacity(0.75)
                    Text("Watch this.").font(.system(.title3, design: .serif))
                }
                .transition(.opacity)
            }
            VStack { Spacer(); Button("Skip", action: skip).font(.headline).frame(minWidth: 88, minHeight: 44).padding(.bottom, 16) }
        }
        .multilineTextAlignment(.center).foregroundStyle(.white).padding(24).background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.6), value: page)
        .task {
            while page <= 11 {
                try? await Task.sleep(for: .seconds(PLWBook.plateTime))
                if Task.isCancelled { return }
                page += 1
            }
        }
    }
}

/// The book in the pause menu: a plate shows once its page is done, blank paper until then. Tap to read it full size.
struct PLWBookShelf: View {
    let done: Set<PLWArea>
    @State private var open: Int?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(1...11, id: \.self) { p in
                    if let a = PLWArea(rawValue: p), done.contains(a) {
                        Button { open = p } label: { PLWPlate(page: p).frame(width: 110, height: 88) }.buttonStyle(.plain)
                    } else {
                        RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.12)).frame(width: 110, height: 88)
                            .overlay(Text("\(p)").font(.footnote).opacity(0.6)).accessibilityLabel("Page \(p), not found yet")
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { open != nil }, set: { if !$0 { open = nil } })) {
            VStack {
                HStack { Spacer(); Button { open = nil } label: { Image(systemName: "xmark").font(.headline).frame(width: 46, height: 46) }.accessibilityLabel("Close") }
                Spacer()
                PLWPlate(page: open ?? 1)
                Text(PLWArea(rawValue: open ?? 1)?.title ?? "").font(PLWBook.hand(40))
                Spacer()
            }
            .foregroundStyle(.white).padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.ignoresSafeArea())
        }
    }
}
