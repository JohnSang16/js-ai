import AVKit
import SwiftUI

/// Vision step extras: the song autoplays with back 15 / play / forward 15, and "visualize max" opens today's reels.
/// Media lives in the gitignored VisionSeed/media folder, so a build without it just shows nothing.
struct VisionMedia: View {
    private static let media = Bundle.main.url(forResource: "VisionSeed", withExtension: nil)?.appendingPathComponent("media")
    @State private var song: AVAudioPlayer?
    @State private var playing = false
    @State private var reels: [URL] = []

    var body: some View {
        VStack(spacing: 10) {
            if song != nil {
                HStack(spacing: 22) {
                    icon("gobackward.15", "back 15 seconds") { skip(-15) }
                    icon(playing ? "pause.fill" : "play.fill", playing ? "pause" : "play") {
                        if playing { song?.pause() } else { song?.play() }
                        playing.toggle()
                    }
                    icon("goforward.15", "forward 15 seconds") { skip(15) }
                }
            }
            PillButton(label: "visualize max", primary: false) {
                song?.pause(); playing = false
                reels = Self.todaysReels()
            }
        }
        .frame(maxWidth: .infinity)
        .task {
            guard song == nil, let url = Self.media?.appendingPathComponent("song.mp3") else { return }
            // audio session setup can block, so it runs off the main thread
            let p = await Task.detached { () -> AVAudioPlayer? in
                let s = AVAudioSession.sharedInstance()
                try? s.setCategory(.playback)
                try? s.setActive(true)
                let p = try? AVAudioPlayer(contentsOf: url)
                p?.numberOfLoops = -1
                p?.prepareToPlay()
                return p
            }.value
            song = p
            playing = p?.play() ?? false
        }
        .onDisappear { song?.stop(); playing = false }
        .fullScreenCover(isPresented: Binding(get: { !reels.isEmpty }, set: { if !$0 { reels = [] } })) {
            ReelsPlayer(urls: reels)
        }
    }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 20)).foregroundStyle(Theme.title).frame(width: 44, height: 44)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label)
    }

    private func skip(_ s: TimeInterval) {
        guard let song else { return }
        song.currentTime = min(max(song.currentTime + s, 0), song.duration - 0.5)
    }

    /// 4 reels a day, same picks all day so reopening can't farm more.
    static func todaysReels(limit: Int = 4) -> [URL] {
        pick(allReels().sorted { $0.lastPathComponent < $1.lastPathComponent },
             day: Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0, limit: limit)
    }

    /// Walks a shuffled ring of all reels, `limit` per day, so back to back days never repeat
    /// (while there are at least 2x limit reels). The ring reshuffles every `count` days.
    static func pick<T>(_ all: [T], day: Int, limit: Int) -> [T] {
        guard !all.isEmpty else { return [] }
        let n = all.count, k = min(limit, n)
        var rng = DayRNG(seed: UInt64(day / n))
        let ring = all.shuffled(using: &rng)
        let start = (day % n) * k
        return (0..<k).map { ring[(start + $0) % n] }
    }

    static func allReels() -> [URL] {
        guard let dir = media?.appendingPathComponent("reels") else { return [] }
        return (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "mp4" } ?? []
    }
}

/// SplitMix64: a tiny seeded generator so the day's shuffle is stable across launches.
struct DayRNG: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E3779B97F4A7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Today's reels as a vertical swipe feed. Only the one on screen plays, each is numbered, and the feed ends.
private struct ReelsPlayer: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var current: Int? = 0

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(urls.indices, id: \.self) { i in
                    ReelPage(url: urls[i], active: current == i, label: "\(i + 1) of \(urls.count)")
                        .containerRelativeFrame([.horizontal, .vertical])
                }
                Text("time for work to make it real.")
                    .font(.geist(size: 17)).foregroundStyle(.white.opacity(0.8))
                    .containerRelativeFrame([.horizontal, .vertical]).id(urls.count)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .ignoresSafeArea()
        .background(.black)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("close reels")
        }
    }
}

private struct ReelPage: View {
    let url: URL
    let active: Bool
    let label: String
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?

    var body: some View {
        VideoPlayer(player: player)
            .overlay(alignment: .topLeading) {
                Text(label).font(.geist(size: 15)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.55), in: Capsule())
                    .padding(.top, 60).padding(.leading, 16)
            }
            .onAppear {
                if looper == nil { looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url)) }
                if active { player.play() }
            }
            .onChange(of: active) { _, on in if on { player.play() } else { player.pause() } }
            .onDisappear { player.pause() }
    }
}
