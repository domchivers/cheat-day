import SwiftUI

/// Today's cheat day and weigh-in cards as a pop-up (19 Dec, design/today-cards-popups-mockup.html, A: "A looks the
/// cleanest"). They sat in the page above "left to eat" and pushed the meals off the screen; now each comes up once on
/// its day, over the page, and the page stays clean. The cards themselves are unchanged.
/// The scale's reading to confirm comes the same way ("what about ... weigh ins"): left alone it counts as usual.
enum TodayPop: String, Identifiable {
    case cheat, confirm, weigh
    var id: String { rawValue }
}

struct TodayPopSheet: View {
    let pop: TodayPop
    /// The cheat day planner or the weekly check-in, once this has closed.
    var go: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        VStack(spacing: 14) {
            card
            Button { dismiss() } label: {
                Text("Not now").font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.top, 26).padding(.bottom, 8)
        .background(GeometryReader { g in Color.clear.preference(key: TodayPopHeight.self, value: g.size.height) })
        .onPreferenceChange(TodayPopHeight.self) { h in if h > 0 { height = h } }
        // answered: the question is gone from the store, and the pop-up goes with it
        .onChange(of: Store.shared.weighInToConfirm == nil) { _, gone in if pop == .confirm && gone { dismiss() } }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        switch pop {
        case .cheat:
            // 20 at the sides, as the card had in the page: its row of ideas runs out to that edge
            CheatDayCard(open: go, hide: { dismiss() }).padding(.horizontal, 20).padding(.vertical, 10)
                .background(CheatDayCard.background, in: shape).clipShape(shape)
        case .confirm:
            if let w = Store.shared.weighInToConfirm {
                WeighInConfirmCard(day: w.day, kg: w.kg, at: w.at).padding(.horizontal, 20).padding(.vertical, 14)
                    .background(Color(.secondarySystemGroupedBackground), in: shape)
            }
        case .weigh:
            WeighInCard(hide: { dismiss() }, review: go).padding(.horizontal, 20).padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: shape)
        }
    }
}

/// The same cards at the top of the morning pop-up, so a morning has one pop-up, not three in a row: the cheat day
/// card on a cheat day, then the weigh-in. Its question, once answered, gives way to what the reading means.
struct MorningCards: View {
    var plan: () -> Void
    var review: () -> Void
    private var store: Store { Store.shared }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 12) {
            if store.isCheatDay(store.today) {
                CheatDayCard(closable: false, open: plan, hide: {}).padding(.horizontal, 20).padding(.vertical, 8)
                    .background(CheatDayCard.background, in: shape).clipShape(shape)
            }
            if let w = store.weighInToConfirm {
                WeighInConfirmCard(day: w.day, kg: w.kg, at: w.at).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.hero, in: shape)
            } else if WeighInCard.today != nil {
                WeighInCard(closable: false, hide: {}, review: review).padding(.horizontal, 16).padding(.vertical, 6)
                    .background(Theme.hero, in: shape)
            }
        }
    }
}

private struct TodayPopHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
