import SwiftUI

/// Posts you've archived: off the feed and your profile, kept here with their likes and comments, seen only by you.
/// A tap on one puts it back or deletes it.
struct PostArchiveView: View {
    @State private var posts: [JSON] = []
    @State private var loaded = false
    @State private var picked: PostBox?
    @State private var failed: String?
    private var feed: Feed { Feed.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Posts you archive are kept here. Only you can see them.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
                if let failed { Text(failed).font(.footnote).foregroundStyle(.orange).padding(.horizontal, 16) }
                if loaded && posts.isEmpty {
                    Text("Nothing archived. Archive a post from its ••• menu and it's kept here.").font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 40).padding(.horizontal, 24)
                } else if !loaded {
                    Skeleton.grid(aspect: PostGrid.aspect)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                    ForEach(keyed(posts)) { e in cell(e.item) }
                }
            }
            .padding(.top, 10).padding(.bottom, 30)
        }
        .navigationTitle("Post archive").navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .confirmationDialog(picked.map { title($0.post) } ?? "", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }), titleVisibility: .visible) {
            if let b = picked {
                Button("Put back on your profile") { Task { await putBack(b.post) } }
                Button("Delete", role: .destructive) { Task { await remove(b.post) } }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func title(_ p: JSON) -> String {
        let name = str(p["name"]).isEmpty ? "This post" : str(p["name"])
        let day = ISO.date(str(p["created_at"]))?.formatted(.dateTime.day().month(.abbreviated).year()) ?? ""
        return day.isEmpty ? name : "\(name), posted \(day)"
    }

    private func reload() async {
        if let got = await feed.archivedPosts() { posts = got; failed = nil }
        else if posts.isEmpty { failed = "Couldn't open your archive. Pull down to try again in a moment." }
        loaded = true
    }

    private func putBack(_ p: JSON) async {
        if await feed.unarchive(p) { withAnimation(.snappy) { posts.removeAll { str($0["id"]) == str(p["id"]) } } }
        else { failed = "Couldn't put that post back. Try again in a moment." }
    }

    private func remove(_ p: JSON) async {
        await feed.delete(p)
        await reload()
    }

    private func cell(_ post: JSON) -> some View {
        let kind = str(post["kind"])
        return Button { picked = PostBox(post: post) } label: {
            Color.clear.aspectRatio(PostGrid.aspect, contentMode: .fit)
                .overlay {
                    if Feed.hasPhoto(post) { FeedPhoto(src: str(post["photo"]), fill: true) }
                    else {
                        ZStack {
                            LinearGradient(colors: [Theme.hero, Theme.accent.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            FoodDot(name: kind == "workout" ? "Workout" : str(post["name"]), size: 50)
                        }
                    }
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if Feed.video(post) != nil { Image(systemName: "play.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).shadow(radius: 3).padding(7) }
                }
        }
        .buttonStyle(.plain)
    }
}
