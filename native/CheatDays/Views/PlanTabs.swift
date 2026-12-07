import SwiftUI
import UIKit

/// Your plan and your goal on one screen, a tab each (19 Nov). The card on Progress opens it: Budget and Cheat day
/// on Plan, the goal (and Weigh-ins' See all) on Goal. They were two screens, and the goal's was easy to miss: a tap
/// in the middle of the card only ever showed the plan. Tabs like the feed's Feed / Explore / People; swipe or tap.
struct PlanTabs: View {
    @State private var tab: Int
    /// (testPull, for the UI test only: the pages held part-way, as a swipe has them)
    init(start: Int = 0, testPull: CGFloat = 0) { _tab = State(initialValue: start); _pull = State(initialValue: testPull) }

    /// How far a swipe has the pages pulled, while it's held; and how far the finger had gone when it was taken up.
    @State private var pull: CGFloat
    @State private var pullFrom: CGFloat?
    /// The finger went up or down first: the screen's own scrolling, and not a swipe whatever it does after.
    @State private var scrolling = false
    /// Where the drag being judged began (a new start is a new drag, if the last one never ended: a scroll took it).
    @State private var dragStart: CGPoint?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                button("Plan", 0); button("Goal", 1)
                Spacer()
            }
            .padding(.horizontal, 18).padding(.top, 6)
            Divider().opacity(0.6)
            // The two screens side by side, slid by the tabs or a swipe (23 Nov). Both other ways hid each screen's
            // top behind this row: a paging TabView (1.4.43–1.4.46: "by default the top is getting cut off"), and a
            // sideways paging ScrollView (1.4.48: the row itself went up under the title, and Goal didn't show). This,
            // 1.4.47's, opened right; its swipe is reworked ("feels a little laggy switch and a text glitch"): it takes
            // the finger after 10 points with no jump, goes at a quarter or a flick, and the screens can't be touched
            // while they're being pulled, so a day's bar the swipe began on doesn't open (it moved with the finger,
            // so the finger was still on it when it lifted, and it opened Sunday).
            GeometryReader { geo in
                let w: CGFloat = geo.size.width
                // One strip, moved as one (24 Nov): each screen offset on its own, the Goal list lagged the Plan
                // screen mid-slide and the two ran over each other ("Your goal" into "Daily budget").
                HStack(alignment: .top, spacing: 0) {
                    BudgetView(embedded: true)
                        .frame(width: w, height: geo.size.height)
                        .allowsHitTesting(tab == 0 && pullFrom == nil).disabled(switchedOff).accessibilityHidden(tab != 0)
                    BodyView(embedded: true, active: tab == 1)
                        .frame(width: w, height: geo.size.height)
                        .allowsHitTesting(tab == 1 && pullFrom == nil).disabled(switchedOff).accessibilityHidden(tab != 1)
                }
                .frame(width: w * 2, height: geo.size.height, alignment: .topLeading)
                .offset(x: -CGFloat(tab) * w + pull)
                .frame(width: w, height: geo.size.height, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())   // (the swipe kept while the screens under it can't be touched)
                .modifier(TabSwipe(width: w, tab: tab, move: { dx in move(dx) }, end: { flick in finish(flick: flick, width: w) }, drag: swipe(width: w)))
            }
            // down behind the tab bar, as the screens it holds were on their own (19 Nov: they stopped above it, on black)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Theme.bg)
        .navigationTitle("Your plan")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A sideways swipe: taken up once it's plainly sideways, the pages following the finger from there (held back at
    /// the ends); past a quarter of the way, or flicked, it's the other tab. Up and down is the screen's own scrolling.
    private func swipe(width w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { (v: DragGesture.Value) in
                if pullFrom == nil {
                    // (24 Nov, "more safe": 20 points sideways, twice as far as up or down; a scroll or a wobbly tap never is)
                    let ax: CGFloat = abs(v.translation.width), ay: CGFloat = abs(v.translation.height)
                    if dragStart != v.startLocation { dragStart = v.startLocation; scrolling = false }
                    if scrolling { return }
                    if ay > 12 && ay >= ax { scrolling = true; return }
                    guard ax >= 20, ax > ay * 2 else { return }
                    // (7 Dec: towards no tab it isn't a swipe; it's a row's own, a weigh-in's Delete)
                    if (tab == 1 && v.translation.width < 0) || (tab == 0 && v.translation.width > 0) { scrolling = true; return }
                    pullFrom = v.translation.width
                }
                move(v.translation.width - (pullFrom ?? 0))
            }
            .onEnded { (v: DragGesture.Value) in
                scrolling = false; dragStart = nil
                guard pullFrom != nil else { return }
                finish(flick: v.predictedEndTranslation.width - v.translation.width, width: w)
            }
    }

    /// The buttons switched off while a swipe is on: only before iOS 18. Switched off, everything on the screens
    /// greyed for the length of the swipe (25 Nov: "can just be normal"); from iOS 18 the swipe is UIKit's own pan,
    /// which takes the touch off the button it began on, so nothing needs switching off.
    private var switchedOff: Bool {
        if #available(iOS 18.0, *) { return false }
        return pullFrom != nil
    }

    /// The pages pulled this far by the finger (held back at the ends).
    private func move(_ dx: CGFloat) {
        if pullFrom == nil { pullFrom = 0 }
        let edge: Bool = (tab == 0 && dx > 0) || (tab == 1 && dx < 0)
        pull = edge ? dx / 4 : dx
    }

    /// The finger up: the other tab past a quarter of the way or flicked, otherwise back.
    private func finish(flick: CGFloat, width w: CGFloat) {
        var next: Int = tab
        if pull < -w / 4 || (pull < -12 && flick < -80) { next = min(1, tab + 1) }
        if pull > w / 4 || (pull > 12 && flick > 80) { next = max(0, tab - 1) }
        withAnimation(.snappy(duration: 0.28)) { tab = next; pull = 0 }
        // (the screens back to being touched only once the finger's well off: lifted on a button, it isn't a tap. 24 Nov:
        // not touchable wasn't enough, a swipe begun on Make every day the same still pressed it and wiped the
        // week's own days, so before iOS 18 the buttons are switched off too while a swipe is on)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pullFrom = nil }
    }

    private func button(_ title: String, _ tag: Int) -> some View {
        let on = tab == tag
        return Button { withAnimation(.snappy) { tab = tag } } label: {
            VStack(spacing: 7) {
                Text(title).font(.headline).foregroundStyle(on ? .primary : .secondary)
                Capsule().fill(on ? Color.primary : .clear).frame(height: 2.5)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Plan and Goal's swipe: from iOS 18 UIKit's pan (SideSwipe), before it SwiftUI's drag as it was.
private struct TabSwipe<G: Gesture>: ViewModifier {
    let width: CGFloat
    let tab: Int
    let move: (CGFloat) -> Void
    let end: (CGFloat) -> Void
    let drag: G
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(SideSwipe(tab: tab, changed: move, ended: { v in end(v / 4) }))
        } else {
            content.simultaneousGesture(drag)
        }
    }
}

/// A sideways pan that begins only when it's plainly sideways (twice as far across as up or down). Once it's begun
/// it takes the touch, as a page swipe does in Apple's own apps: a button the finger came down on doesn't fire when
/// it lifts, and doesn't need switching off (and greying) to stop it. The screens' own up-and-down scrolling still
/// runs alongside it, as with the drag before.
@available(iOS 18.0, *)
private struct SideSwipe: UIGestureRecognizerRepresentable {
    /// The tab showing. Towards a side with no tab the pan never begins (7 Dec: swiping a weigh-in for Delete on Goal
    /// dragged the whole screen along with the row), so a row's own swipe, or the back swipe on Plan, has the finger.
    var tab: Int
    /// Pulled this far since it began.
    var changed: (CGFloat) -> Void
    /// Let go at this speed across, in points a second.
    var ended: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var from: CGFloat = 0
        var tab: Int = 0
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let t: CGPoint = p.translation(in: p.view)
            if (tab == 1 && t.x < 0) || (tab == 0 && t.x > 0) { return false }
            return abs(t.x) > abs(t.y) * 2
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool {
            o is UIPanGestureRecognizer && o.view is UIScrollView
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) { context.coordinator.tab = tab }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        context.coordinator.tab = tab
        return g
    }
    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        let c = context.coordinator, x: CGFloat = r.translation(in: r.view).x
        switch r.state {
        case .began: c.from = x; changed(0)
        case .changed: changed(x - c.from)
        case .ended: ended(r.velocity(in: r.view).x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }
}

/// For the UI test: Your plan as Progress opens it, pushed onto a navigation stack, to check each screen opens with
/// its top showing (23 Nov).
struct PlanTabsHarness: View {
    /// Not 0: Goal opened held that far mid-swipe, to check its card keeps its width (24 Nov).
    var pull: CGFloat = 0
    @State private var open = false
    var body: some View {
        NavigationStack {
            Button("Open your plan") { open = true }
                .navigationTitle("Progress")
                .navigationDestination(isPresented: $open) { PlanTabs(start: pull == 0 ? 0 : 1, testPull: pull) }
        }
    }
}

extension View {
    /// The screen's title, except where whatever it's inside gives one.
    @ViewBuilder func titled(_ t: String, unless inside: Bool) -> some View {
        if inside { self } else { self.navigationTitle(t).navigationBarTitleDisplayMode(.inline) }
    }
}
