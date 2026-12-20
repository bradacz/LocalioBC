import AVFoundation
import XCTest
@testable import LocalioBC

final class ClipMusicTests: XCTestCase {
    private func clip(_ length: Double = 18) -> VideoClip {
        let size = CGSize(width: 640, height: 360)
        return VideoClip(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4"),
            fileName: "clip.mp4", fileSizeBytes: 1200, duration: CMTime(seconds: length, preferredTimescale: 600),
            naturalSize: size, preferredTransform: .identity, displaySize: size, nominalFrameRate: 30,
            hasAudio: true, estimatedDataRate: 1_000_000)
    }

    private func music() throws -> ClipMusic {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 240_000))
        buffer.frameLength = 240_000
        buffer.floatChannelData?[0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try file.write(from: buffer)
        return ClipMusic(trackID: "test", title: "Test", fileURL: url, duration: 15, startOffset: 2,
                         originalVolume: 0.4, localFile: SoundTemporaryFile(url), isShared: false)
    }

    @MainActor
    func testMatchUsesExactTrimAndOffsetWithoutRoundingOrChangingOtherClips() throws {
        let editor = EditorViewModel()
        var first = clip()
        first.trimStart = 2
        first.trimEnd = 12
        let other = clip()
        editor.clips = [first, other]
        editor.selectedClipID = first.id
        editor.exportMode = .separate
        editor.settings.compressionMode = .passthrough
        editor.applyMusic(try music(), to: first.id, matchVideo: true, muteOriginal: true)
        XCTAssertNil(editor.errorMessage)
        XCTAssertEqual(editor.clips[0].outputDuration, 13, accuracy: 1e-8)
        XCTAssertEqual(editor.clips[0].trimmedDuration, 10)
        XCTAssertEqual(editor.clips[1], other)
        XCTAssertEqual(editor.settings.compressionMode, .preset)
        XCTAssertEqual(editor.player.volume, 0)
        XCTAssertTrue(editor.clips[0].hasAudibleMusic)
        editor.toggleOriginalAudio()
        XCTAssertEqual(editor.player.volume, 0.4, accuracy: 0.001)
        editor.setRemoveAudio(true)
        XCTAssertTrue(editor.player.isMuted)
        XCTAssertTrue(editor.settings.includesAudio(for: [editor.clips[0]]))
        editor.setRemoveAudio(false)
        editor.applyMusic(nil, to: first.id, matchVideo: false)
        XCTAssertNil(editor.clips.first?.music)
        XCTAssertEqual(editor.player.volume, 1)
        XCTAssertEqual(editor.clips[0].outputDuration, 13, accuracy: 1e-8)
    }

    @MainActor
    func testComposedPreviewKeepsMusicAudibleWhenAllSourcesAreMuted() async throws {
        let editor = EditorViewModel(previewBuilder: { _, _ in AVPlayerItem(asset: AVMutableComposition()) })
        let input = clip()
        editor.clips = [input]
        editor.selectedClipID = input.id
        editor.applyMusic(try music(), to: input.id, matchVideo: false, muteOriginal: true)
        editor.setRemoveAudio(true)
        editor.setComposedPreviewEnabled(true)
        for _ in 0..<100 where editor.isBuildingPreview {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(editor.isBuildingPreview)
        XCTAssertTrue(editor.isPreviewingComposedResult)
        XCTAssertFalse(editor.player.isMuted)
        XCTAssertEqual(editor.player.volume, 1)
        editor.setComposedPreviewEnabled(false)
        XCTAssertTrue(editor.player.isMuted)
        XCTAssertEqual(editor.player.volume, 0)
    }

    @MainActor
    func testMusicFollowVideoRespectsManualSpeedAndTrimAndReleasesFile() throws {
        let editor = EditorViewModel()
        let input = clip()
        editor.clips = [input]
        editor.selectedClipID = input.id
        editor.setSelectedPlaybackRate(0.5)
        editor.applyMusic(try music(), to: input.id, matchVideo: false)
        let file = try XCTUnwrap(editor.clips[0].music?.fileURL)
        XCTAssertEqual(editor.totalOutputDuration, 36)
        editor.updateTrim(start: 3, end: 12, seekTo: nil)
        XCTAssertEqual(editor.totalOutputDuration, 18)
        XCTAssertEqual(editor.clips[0].music?.availableDuration, 13)
        var snapshot = editor.clips
        editor.removeClip(input.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(snapshot[0].music?.fileURL, file)
        snapshot.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    @MainActor
    func testOutOfRangeFitLeavesPreviousEditIntact() throws {
        let editor = EditorViewModel()
        let input = clip(1)
        editor.clips = [input]
        editor.selectedClipID = input.id
        editor.applyMusic(try music(), to: input.id, matchVideo: true, muteOriginal: true)
        XCTAssertNotNil(editor.errorMessage)
        XCTAssertEqual(editor.clips, [input])
    }

    @MainActor
    func testPerClipMuteWithoutMusicSurvivesSelectionAndGlobalSwitch() {
        let editor = EditorViewModel()
        let first = clip()
        let second = clip()
        editor.clips = [first, second]
        editor.selectedClipID = first.id
        editor.toggleOriginalAudio()
        XCTAssertEqual(editor.player.volume, 0)
        XCTAssertFalse(editor.settings.includesAudio(for: [editor.clips[0]]))
        editor.selectClip(second.id)
        XCTAssertEqual(editor.player.volume, 1)
        editor.setRemoveAudio(true)
        XCTAssertFalse(editor.settings.includesAudio(for: editor.clips))
        editor.setRemoveAudio(false)
        editor.selectClip(first.id)
        XCTAssertEqual(editor.player.volume, 0)
        XCTAssertEqual(editor.clips[1], second)
        editor.toggleOriginalAudio()
        XCTAssertEqual(editor.player.volume, 1)
    }
}
