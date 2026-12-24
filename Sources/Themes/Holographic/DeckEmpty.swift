import SwiftUI

/// Shown when there are no keys: a fan of blank cards and the three ways to fill the deck.
struct DeckEmpty: View {
    let add, paste: () -> Void
    @State private var open = false
    private static let shown = ["GITHUB_TOKEN", "GEMINI_API_KEY", "ANTHROPIC_API_KEY", "OPENAI_API_KEY", "HF_TOKEN"]
    @Pace private var pace
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(Array(Self.shown.enumerated()), id: \.element) { i, name in
                    let t = Double(i) - Double(Self.shown.count - 1) / 2
                    SampleCard(provider: Provider.of(name), size: CGSize(width: 104, height: 146)) { EmptyView() }
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
                        .rotationEffect(.degrees(open ? t * 10 : 0), anchor: UnitPoint(x: 0.5, y: 1.6))
                        .offset(x: open ? t * 46 : 0)
                }
            }
            .frame(height: 176).accessibilityHidden(true)
            DeckHeading("Your deck is empty", size: 30).padding(.top, 20)
            Text("Every key you save becomes a card. Your agents find it by name.")
                .font(HoloText.font(.label, 14)).fixedSize(horizontal: false, vertical: true).foregroundStyle(Theme.dim).multilineTextAlignment(.center).padding(.top, 6)
            HStack(spacing: 10) {
                Button(action: paste) { HStack(spacing: 8) { HoloText("Paste a key", .label, 13, .medium); KeyCap("⌘V") } }.buttonStyle(Glass(height: 38))
                Button(action: add) { HoloLabel("Add a key", "plus") }.buttonStyle(Pill())
            }.padding(.top, 22)
            Label { HoloText("You can also drop a .env file anywhere in this window", .label, 13) } icon: { Image(systemName: "arrow.down.doc") }
                .font(.system(size: 13)).foregroundStyle(Theme.dim).padding(.top, 18)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(pace.spring(0.55, bounce: 0.3)?.delay(0.1)) { open = true } }
    }
}
