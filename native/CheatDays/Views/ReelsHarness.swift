import AVFoundation
import SwiftUI

/// For the reels UI test (-uitest-reels, 29 Nov): a Profile-like tab with two video posts, opened the way the Profile
/// opens reels, as a see-through full-screen cover over a tab bar. Anything letting what's behind show through (1.4.87:
/// the tab bar under the comment bar, the top cut off) then shows in the test's screenshots. Its clips are made here:
/// 20 seconds each, 9:16, a solid colour with a yellow band along the very top and bottom (so an edge cut off shows)
/// and a white bar moving down it.
struct ReelsHarness: View {
    @State private var posts: [JSON] = []
    @State private var reels: ReelStart?
    @State private var tab = 1

    var body: some View {
        TabView(selection: $tab) {
            Text("Feed").tabItem { Label("Feed", systemImage: "house") }.tag(0)
            VStack(spacing: 20) {
                Text("Profile").font(.largeTitle.weight(.heavy))
                if posts.isEmpty { ProgressView("Making the clips") }
                else {
                    Button("Open reels") { reels = ReelStart(id: "reel-0") }.buttonStyle(.borderedProminent).accessibilityIdentifier("openReels")
                    // not the first one: the pages have to be moved there (10 Dec: the tapped reel's sound over the first reel's frozen picture)
                    Button("Open the second reel") { reels = ReelStart(id: "reel-1") }.buttonStyle(.bordered).accessibilityIdentifier("openReel1")
                    Button("Open the fourth reel") { reels = ReelStart(id: "reel-3") }.buttonStyle(.bordered).accessibilityIdentifier("openReel3")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.12))
            .tabItem { Label("Profile", systemImage: "person") }.tag(1)
        }
        .fullScreenCover(item: $reels) { r in ReelsView(posts: posts, startAt: r.id) }
        .preferredColorScheme(.dark)
        .task {
            guard posts.isEmpty else { return }
            let iso = ISO8601DateFormatter()
            var made: [JSON] = [], clips: [URL] = []
            for (i, tint) in [UIColor.systemTeal, UIColor.systemOrange].enumerated() {
                if let url = await Self.clip(named: "reel-test-\(i)", tint: tint) { clips.append(url) }
            }
            // five reels from the two clips, teal and orange in turn
            for i in 0..<5 where clips.count == 2 {
                let url = clips[i % 2]
                made.append(["id": "reel-\(i)", "owner": "test-owner-\(i)", "kind": "photo", "name": "", "kcal": 0, "macros": [:] as JSON,
                             "caption": "Test reel \(i)", "created_at": iso.string(from: Date().addingTimeInterval(-Double(i) * 3600)),
                             "photo": NSNull(), "payload": [:] as JSON,
                             "extra": ["video": url.absoluteString, "aspect": 0.5625] as JSON])
            }
            posts = made
        }
    }

    /// A 20-second 9:16 clip, written to the temporary folder.
    @MainActor static func clip(named name: String, tint: UIColor, seconds: Int = 20) async -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".mp4")
        try? FileManager.default.removeItem(at: url)
        let w = 360, h = 640, fps: Int32 = 10
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for f in 0..<(seconds * Int(fps)) {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { return nil }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let pb = made else { return nil }
            CVPixelBufferLockBaseAddress(pb, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                ctx.setFillColor(tint.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.setFillColor(UIColor.white.withAlphaComponent(0.85).cgColor)
                ctx.fill(CGRect(x: 0, y: CGFloat(f % 60) / 60 * CGFloat(h - 40), width: CGFloat(w), height: 40))
                ctx.setFillColor(UIColor.systemYellow.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: 16)); ctx.fill(CGRect(x: 0, y: h - 16, width: w, height: 16))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: fps))
        }
        input.markAsFinished()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in writer.finishWriting { c.resume() } }
        return writer.status == .completed ? url : nil
    }
}
