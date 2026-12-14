import AVKit
import SwiftUI

/// Vision step extras: the song autoplays (pause button), and a button opens the reels shuffled.
/// Media lives in the gitignored VisionSeed/media folder, so a build without it just shows nothing.
struct VisionMedia: View {
    private static let media = Bundle.main.url(forResource: "VisionSeed", withExtension: nil)?.appendingPathComponent("media")
    @State private var song: AVAudioPlayer?
    @State private var playing = false
    @State private var reels: [URL] = []

    var body: some View {
        HStack(spacing: 10) {
            if song != nil {
                PillButton(label: playing ? "pause" : "play", primary: false) {
                    if playing { song?.pause() } else { song?.play() }
                    playing.toggle()
                }
            }
            PillButton(label: "reels", primary: false) {
                song?.pause(); playing = false
                reels = Self.allReels().shuffled()
            }
        }
        .onAppear {
            guard song == nil, let url = Self.media?.appendingPathComponent("song.mp3") else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            song = try? AVAudioPlayer(contentsOf: url)
            song?.numberOfLoops = -1
            playing = song?.play() ?? false
        }
        .onDisappear { song?.stop(); playing = false }
        .fullScreenCover(isPresented: Binding(get: { !reels.isEmpty }, set: { if !$0 { reels = [] } })) {
            ReelsPlayer(urls: reels)
        }
    }

    static func allReels() -> [URL] {
        guard let dir = media?.appendingPathComponent("reels") else { return [] }
        return (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "mp4" } ?? []
    }
}

/// Plays the shuffled reels back to back, looping the whole list. Tap anywhere for the next one.
private struct ReelsPlayer: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VideoPlayer(player: player).ignoresSafeArea().onTapGesture { player.advanceToNextItem() }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("close reels")
        }
        .background(.black)
        .onAppear {
            // ponytail: loops one queue of all reels; tap skips, reshuffle happens on reopen
            let comp = AVMutableComposition()
            for u in urls {
                let a = AVURLAsset(url: u)
                try? comp.insertTimeRange(CMTimeRange(start: .zero, duration: a.duration), of: a, at: comp.duration)
            }
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: comp))
            player.play()
        }
        .onDisappear { player.pause() }
    }
}
