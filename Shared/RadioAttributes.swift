#if os(iOS)
import ActivityKit
import DeWaltSoundKit

nonisolated struct RadioAttributes: ActivityAttributes {
    typealias ContentState = NowPlaying
    let server: String
}
#endif
