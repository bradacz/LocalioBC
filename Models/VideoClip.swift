import AppKit
import AVFoundation
import Foundation

/// Music is timed on the edited output and never inherits the source video's speed.
struct ClipMusic: Equatable, Sendable {
    let trackID: String
    let title: String
    let fileURL: URL
    let duration: Double
    var startOffset: Double = 0
    var volume: Double = 0.7
    var originalVolume: Double = 1
    var loop = true
    var fadeIn: Double = 0
    var fadeOut: Double = 0.5
    // Keep the downloaded file alive across asynchronous preview and export snapshots.
    var localFile: SoundTemporaryFile? = nil
    var projectID: String? = nil
    var isOwn = false
    var isShared = true
    var duckingDB: Double = -14

    var availableDuration: Double {
        guard duration.isFinite, startOffset.isFinite else { return 0 }
        return max(0, duration - max(0, startOffset))
    }

    func matchingPlaybackRate(for clip: VideoClip) -> Double? {
        guard availableDuration > 0 else { return nil }
        let rate = clip.trimmedDuration / availableDuration
        return VideoClip.playbackRateRange.contains(rate) ? rate : nil
    }

    /// Scale both ramps proportionally when a short edit would make them overlap.
    func fades(for audibleDuration: Double) -> (intro: Double, outro: Double) {
        let intro = max(0, fadeIn)
        let outro = max(0, fadeOut)
        let scale = min(1, audibleDuration / max(0.001, intro + outro))
        return (intro * scale, outro * scale)
    }

    func gain(at elapsed: Double, outputDuration: Double) -> Float {
        let end = loop ? outputDuration : min(availableDuration, outputDuration)
        guard availableDuration > 0, elapsed >= 0, elapsed < end else { return 0 }
        let (intro, outro) = fades(for: end)
        let level = min(1, max(0, volume))
        if elapsed < intro { return Float(level * elapsed / intro) }
        if end - elapsed < outro { return Float(level * (end - elapsed) / outro) }
        return Float(level)
    }
}

/// Reprezentuje jeden načtený videoklip včetně jeho časového a obrazového ořezu.
struct VideoClip: Identifiable, Equatable {
    static let playbackRateRange: ClosedRange<Double> = 0.25...4

    let id: UUID
    let url: URL
    let fileName: String
    let fileSizeBytes: Int64
    let duration: CMTime
    let naturalSize: CGSize
    let preferredTransform: CGAffineTransform
    let displaySize: CGSize
    let nominalFrameRate: Float
    let hasAudio: Bool
    let estimatedDataRate: Float

    var trimStart: Double
    var trimEnd: Double
    var cropRect: CGRect
    var cropAspectRatio: AspectRatioPreset = .original
    var playbackRate: Double = 1
    var music: ClipMusic?
    var isOriginalAudioMuted = false
    var thumbnails: [NSImage]

    init(
        id: UUID = UUID(),
        url: URL,
        fileName: String,
        fileSizeBytes: Int64,
        duration: CMTime,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        displaySize: CGSize,
        nominalFrameRate: Float,
        hasAudio: Bool,
        estimatedDataRate: Float,
        thumbnails: [NSImage] = []
    ) {
        self.id = id
        self.url = url
        self.fileName = fileName
        self.fileSizeBytes = fileSizeBytes
        self.duration = duration
        self.naturalSize = naturalSize
        self.preferredTransform = preferredTransform
        self.displaySize = displaySize
        self.nominalFrameRate = nominalFrameRate
        self.hasAudio = hasAudio
        self.estimatedDataRate = estimatedDataRate
        self.trimStart = 0
        self.trimEnd = max(0.1, duration.seconds)
        self.cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        self.thumbnails = thumbnails
    }

    var durationSeconds: Double {
        max(0.1, duration.seconds)
    }

    var trimmedDuration: Double {
        max(0.1, trimEnd - trimStart)
    }

    /// Source times remain unchanged; only the edited output timeline is scaled.
    var effectivePlaybackRate: Double {
        playbackRate.isFinite
            ? min(Self.playbackRateRange.upperBound, max(Self.playbackRateRange.lowerBound, playbackRate))
            : 1
    }

    var outputDuration: Double {
        trimmedDuration / effectivePlaybackRate
    }

    var isSpeedAdjusted: Bool {
        abs(effectivePlaybackRate - 1) > 0.000_001
    }

    var hasAudibleMusic: Bool { (music?.volume ?? 0) > 0 }

    var originalAudioVolume: Float {
        guard hasAudio, !isOriginalAudioMuted else { return 0 }
        return Float(min(1, max(0, music?.originalVolume ?? 1)))
    }

    var croppedDisplaySize: CGSize {
        CGSize(
            width: max(2, displaySize.width * cropRect.width),
            height: max(2, displaySize.height * cropRect.height)
        )
    }

    var isTrimmed: Bool {
        trimStart > 0.02 || trimEnd < (durationSeconds - 0.02)
    }

    var isCropped: Bool {
        abs(cropRect.origin.x) > 0.002
            || abs(cropRect.origin.y) > 0.002
            || abs(cropRect.width - 1.0) > 0.002
            || abs(cropRect.height - 1.0) > 0.002
    }
}
