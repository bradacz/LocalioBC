import AVFoundation
import Foundation
import Observation

/// A snapshot used by an asynchronous preview or export owns the same file as its clip.
final class SoundTemporaryFile: Sendable, Equatable {
    let fileURL: URL

    init(_ url: URL) {
        fileURL = url
    }

    static func == (lhs: SoundTemporaryFile, rhs: SoundTemporaryFile) -> Bool {
        lhs.fileURL == rhs.fileURL
    }

    deinit {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Clip mode uses the original video timeline so trimming and scrubbing remain responsive.
/// Music follows elapsed output time, independently of the video's playback speed.
@MainActor
final class ClipMusicPlayback {
    private var audio: AVAudioPlayer?

    func load(_ music: ClipMusic?) throws {
        audio?.stop()
        audio = nil
        guard let music, music.volume > 0 else { return }
        let player = try AVAudioPlayer(contentsOf: music.fileURL)
        guard player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
        audio = player
    }

    func pause() {
        audio?.pause()
    }

    func sync(clip: VideoClip, sourceTime: Double, playing: Bool) {
        guard let audio, let music = clip.music else { return }
        let elapsed = (sourceTime - clip.trimStart) / clip.effectivePlaybackRate
        let available = music.availableDuration
        guard playing, elapsed.isFinite, elapsed >= 0, elapsed < clip.outputDuration,
              available > 0, music.loop || elapsed < available else {
            audio.pause()
            return
        }
        let position = music.startOffset + elapsed.truncatingRemainder(dividingBy: available)
        if !audio.isPlaying || abs(audio.currentTime - position) > 0.075 {
            audio.currentTime = position
        }
        audio.volume = music.gain(at: elapsed, outputDuration: clip.outputDuration)
        if !audio.isPlaying { audio.play() }
    }
}

@MainActor
@Observable
final class SoundUsageLog {
    static let shared = SoundUsageLog()
    static let enabledKey = "localioSoundRecordUsage"
    private(set) var receipt: String?
    private(set) var error: String?
    private var previous: Task<Void, Never>?
    private var generation = UUID()

    func record(_ event: SoundUsageEvent, music: ClipMusic?, clipID: UUID) {
        guard let music, music.isShared, UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        let pending = previous
        let session = generation
        let id = music.trackID
        previous = Task {
            await pending?.value
            guard session == generation, UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
            do {
                let key = try LocalioSoundAPI.savedKey()
                guard !key.isEmpty else { return }
                let result = try await LocalioSoundAPI(apiKey: key).usage(
                    trackID: id, event: event, draftID: clipID.uuidString
                )
                guard session == generation else { return }
                receipt = result
                error = nil
            } catch {
                guard session == generation else { return }
                self.error = error.localizedDescription
            }
        }
    }

    func reset() {
        generation = UUID()
        receipt = nil
        error = nil
        previous?.cancel()
        previous = nil
    }
}

extension LocalioSoundAPI {
    /// Catalog durations can be rounded. Match the movie to the actual downloaded samples.
    func downloadMusic(_ track: SoundTrack, originalVolume: Double = 1) async throws -> ClipMusic {
        let file = SoundTemporaryFile(try await audio(track, preview: false))
        try Task.checkCancellation()
        let asset = AVURLAsset(url: file.fileURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let audio = try await asset.loadTracks(withMediaType: .audio).first else {
            throw CompositionBuilderError.invalidMusic(track.title)
        }
        let length = try await audio.load(.timeRange).duration.seconds
        guard length.isFinite, length >= 0.1 else { throw CompositionBuilderError.invalidMusic(track.title) }
        try Task.checkCancellation()
        return ClipMusic(trackID: track.id, title: track.title, fileURL: file.fileURL, duration: length,
                          originalVolume: originalVolume, localFile: file, projectID: track.projectID,
                          isOwn: track.isOwn, isShared: track.isShared, duckingDB: track.duckingDB)
    }
}
