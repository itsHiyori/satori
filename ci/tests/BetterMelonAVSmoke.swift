import AVFoundation
import Foundation

@available(macOS 13, *)
@main
enum BetterMelonAVSmoke {
    @MainActor
    static func main() async throws {
        let episodes = try await BetterMelon.episodes(for: 154587)
        guard let episode = episodes.first(where: { $0.number == 1 }) else {
            throw BetterMelon.PlaybackError.unavailable
        }
        let playback = try await BetterMelon.playback(for: episode, title: "Frieren")
        let player = AVPlayer(url: playback.url)
        player.isMuted = true
        player.play()
        for _ in 0..<45 {
            if let error = player.currentItem?.error { throw error }
            if player.currentTime().seconds > 1 {
                player.pause()
                print("AVPlayer played the Bettermelon HLS stream")
                return
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw URLError(.timedOut)
    }
}
