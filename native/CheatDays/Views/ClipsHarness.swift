import SwiftUI

/// For the video editor's UI test (-uitest-clips, 30 Nov): the editor opened on two made-up clips (ReelsHarness makes
/// them), so its tool row and the Add music sheet can be seen in screenshots without picking clips from Photos.
struct ClipsHarness: View {
    @State private var clips: [Clip] = []

    var body: some View {
        Group {
            if clips.isEmpty {
                ProgressView("Making the clips").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
            } else {
                MultiClipEditor(clips: clips, close: {}, done: { _ in })
            }
        }
        .preferredColorScheme(.dark)
        .task {
            guard clips.isEmpty else { return }
            // (the first-time tips would cover the tools)
            UserDefaults.standard.set(true, forKey: "editor.tips.1")
            var made: [Clip] = []
            for (i, tint) in [UIColor.systemTeal, UIColor.systemOrange].enumerated() {
                guard let url = await ReelsHarness.clip(named: "clips-test-\(i)", tint: tint, seconds: 6) else { continue }
                made.append(Clip(source: url, length: 6, start: 0, end: 6, soundOn: false))
            }
            clips = made
        }
    }
}
