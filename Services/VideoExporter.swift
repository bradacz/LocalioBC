import AVFoundation
import CoreVideo
import Foundation

enum VideoExporterError: LocalizedError {
    case cancelled
    case cannotCreateExportSession
    case readerFailed(String)
    case writerFailed(String)
    case failedToMoveOutput(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return tr("Export videa byl zrušen.")
        case .cannotCreateExportSession:
            return tr("Nepodařilo se inicializovat exportní relaci.")
        case .readerFailed(let reason):
            return tr("Chyba při čtení zdrojového videa: %@", reason)
        case .writerFailed(let reason):
            return tr("Chyba při ukládání výsledného videa: %@", reason)
        case .failedToMoveOutput(let reason):
            return tr("Nepodařilo se uložit výstupní soubor: %@", reason)
        }
    }
}

struct ExportResult: Sendable {
    let outputURL: URL
    let fileSizeBytes: Int64
    let usedPassthrough: Bool
}

enum VideoExporter {
    /// Exportuje upravené klipy na zvolené URL a průběžně hlásí postup (0.0 ... 1.0).
    static func export(
        clips: [VideoClip],
        settings: ExportSettings,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> ExportResult {
        try Task.checkCancellation()
        try settings.validateTargetSize(for: clips)
        onProgress(0.0)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalioBC-\(UUID().uuidString)")
            .appendingPathExtension(settings.container.fileExtension)

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        var usedPassthrough = false

        if settings.canUsePassthrough(for: clips), let clip = clips.first {
            let source = AVURLAsset(url: clip.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let asset: AVAsset
            if settings.removeAudio || clip.isOriginalAudioMuted {
                let composition = AVMutableComposition()
                let sourceTracks = try await source.loadTracks(withMediaType: .video)
                guard let sourceTrack = sourceTracks.first,
                      let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                    throw CompositionBuilderError.missingVideoTrack(clip.fileName)
                }
                let range = try await sourceTrack.load(.timeRange)
                track.preferredTransform = try await sourceTrack.load(.preferredTransform)
                try track.insertTimeRange(range, of: sourceTrack, at: range.start)
                asset = composition
            } else {
                asset = source
            }
            let compatible = await isPassthroughCompatible(
                asset: asset,
                outputFileType: settings.container.avFileType
            )
            if compatible {
                try await exportPassthrough(
                    asset: asset,
                    clip: clip,
                    outputFileType: settings.container.avFileType,
                    tempURL: tempURL,
                    onProgress: onProgress
                )
                usedPassthrough = true
            } else {
                try await exportTranscoded(
                    clips: clips,
                    settings: settings,
                    tempURL: tempURL,
                    onProgress: onProgress
                )
            }
        } else {
            try await exportTranscoded(
                clips: clips,
                settings: settings,
                tempURL: tempURL,
                onProgress: onProgress
            )
        }

        try Task.checkCancellation()
        try moveReplacingDestination(from: tempURL, to: destinationURL)
        onProgress(1.0)

        let size = (try? FileManager.default.attributesOfItem(atPath: destinationURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        return ExportResult(outputURL: destinationURL, fileSizeBytes: size, usedPassthrough: usedPassthrough)
    }

    private static func exportPassthrough(
        asset: AVAsset,
        clip: VideoClip,
        outputFileType: AVFileType,
        tempURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let session = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetPassthrough
        ) else {
            throw VideoExporterError.cannotCreateExportSession
        }

        let start = CMTime(seconds: max(0, clip.trimStart), preferredTimescale: 600)
        let end = CMTime(seconds: min(clip.durationSeconds, clip.trimEnd), preferredTimescale: 600)
        if clip.isTrimmed && CMTimeCompare(end, start) > 0 {
            session.timeRange = CMTimeRange(start: start, end: end)
        }
        session.shouldOptimizeForNetworkUse = true

        let box = UncheckedExportSessionBox(session)

        if #available(macOS 15.0, *) {
            let progressTask = Task {
                for await state in box.session.states(updateInterval: 0.08) {
                    if Task.isCancelled { break }
                    if case .exporting(let progress) = state {
                        onProgress(min(0.99, progress.fractionCompleted))
                    }
                }
            }
            defer { progressTask.cancel() }

            do {
                try await withTaskCancellationHandler {
                    try await box.session.export(to: tempURL, as: outputFileType)
                } onCancel: {
                    box.session.cancelExport()
                }
            } catch is CancellationError {
                throw VideoExporterError.cancelled
            } catch {
                if Task.isCancelled {
                    throw VideoExporterError.cancelled
                }
                throw VideoExporterError.writerFailed(error.localizedDescription)
            }
        } else {
            try await exportSessionLegacy(
                box: box,
                tempURL: tempURL,
                outputFileType: outputFileType,
                onProgress: onProgress
            )
        }
    }

    private static func isPassthroughCompatible(asset: AVAsset, outputFileType: AVFileType) async -> Bool {
        await withCheckedContinuation { continuation in
            AVAssetExportSession.determineCompatibility(
                ofExportPreset: AVAssetExportPresetPassthrough,
                with: asset,
                outputFileType: outputFileType
            ) { isCompatible in
                continuation.resume(returning: isCompatible)
            }
        }
    }

    @available(macOS, deprecated: 15.0)
    private static func exportSessionLegacy(
        box: UncheckedExportSessionBox,
        tempURL: URL,
        outputFileType: AVFileType,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        box.session.outputURL = tempURL
        box.session.outputFileType = outputFileType

        let poller = Task {
            while !Task.isCancelled {
                onProgress(Double(min(0.99, box.session.progress)))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { poller.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                box.session.exportAsynchronously {
                    switch box.session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: VideoExporterError.cancelled)
                    default:
                        let msg = box.session.error?.localizedDescription ?? tr("Neznámá chyba exportu")
                        continuation.resume(throwing: VideoExporterError.writerFailed(msg))
                    }
                }
            }
        } onCancel: {
            box.session.cancelExport()
        }
    }

    private static func exportTranscoded(
        clips: [VideoClip],
        settings: ExportSettings,
        tempURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        // AVFoundation reads file URLs lazily, even after the last use of the clip models.
        defer { withExtendedLifetime(clips) {} }
        let built = try await CompositionBuilder.build(clips: clips, settings: settings)
        try Task.checkCancellation()

        let videoBitrate = settings.resolvedVideoBitrate(
            outputSize: built.renderSize,
            fps: built.targetFPS,
            totalDuration: built.totalDuration,
            hasAudio: built.hasAudio,
            hasMusic: clips.contains(where: \.hasAudibleMusic)
        )
        let audioBitrate = settings.resolvedAudioBitrate(totalDuration: built.totalDuration)
        let needsMix = clips.contains { $0.music != nil || $0.isOriginalAudioMuted }
        let renderedAudioURL: URL?
        if built.originalAudioTrack != nil && clips.contains(where: \.isSpeedAdjusted) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("LocalioBC-audio-\(UUID().uuidString).caf")
            do {
                try await VarispeedAudioRenderer.render(clips: clips, built: built, to: url)
                renderedAudioURL = url
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        } else {
            renderedAudioURL = nil
        }
        defer { if let renderedAudioURL { try? FileManager.default.removeItem(at: renderedAudioURL) } }

        // Keep the original track ID and its volume automation when replacing scaled audio.
        // Only the source audio is rendered at varispeed. Music stays on the output clock.
        let audioAsset: AVAsset
        if let renderedAudioURL {
            let rendered = AVURLAsset(url: renderedAudioURL)
            if needsMix, let original = built.originalAudioTrack {
                guard let track = try await rendered.loadTracks(withMediaType: .audio).first else {
                    throw VideoExporterError.readerFailed(tr("Čtení audio stopy selhalo."))
                }
                let range = try await track.load(.timeRange)
                original.removeTimeRange(CMTimeRange(start: .zero, duration: built.composition.duration))
                try original.insertTimeRange(range, of: track, at: .zero)
                audioAsset = built.composition
            } else {
                audioAsset = rendered
            }
        } else {
            audioAsset = built.composition
        }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: built.composition)
        } catch {
            throw VideoExporterError.readerFailed(error.localizedDescription)
        }

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: tempURL, fileType: settings.container.avFileType)
        } catch {
            throw VideoExporterError.writerFailed(error.localizedDescription)
        }
        writer.shouldOptimizeForNetworkUse = true

        let compVideoTracks = built.composition.tracks(withMediaType: .video)
        let videoOutputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]
        let videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: compVideoTracks,
            videoSettings: videoOutputSettings
        )
        videoOutput.videoComposition = built.videoComposition
        videoOutput.alwaysCopiesSampleData = false

        guard reader.canAdd(videoOutput) else {
            throw VideoExporterError.readerFailed(tr("Nelze připojit obrazový výstup čtečky."))
        }
        reader.add(videoOutput)

        var compressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: videoBitrate,
            AVVideoExpectedSourceFrameRateKey: built.targetFPS,
            AVVideoMaxKeyFrameIntervalKey: Int(max(15, built.targetFPS * 2))
        ]
        if settings.codec == .h264 {
            compressionProperties[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        let videoInputSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.avCodec,
            AVVideoWidthKey: Int(built.renderSize.width),
            AVVideoHeightKey: Int(built.renderSize.height),
            AVVideoCompressionPropertiesKey: compressionProperties
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoInputSettings)
        videoInput.expectsMediaDataInRealTime = false

        guard writer.canAdd(videoInput) else {
            throw VideoExporterError.writerFailed(tr("Nepodporované nastavení video enkodéru."))
        }
        writer.add(videoInput)

        var audioOutput: AVAssetReaderOutput?
        var audioReader: AVAssetReader?
        var audioInput: AVAssetWriterInput?

        let compAudioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        if built.hasAudio {
            guard let firstAudio = compAudioTracks.first else {
                throw VideoExporterError.readerFailed(tr("Čtení audio stopy selhalo."))
            }
            let pcmSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            let dedicatedAudioReader = try AVAssetReader(asset: audioAsset)
            let aOut: AVAssetReaderOutput
            if needsMix {
                let mixed = AVAssetReaderAudioMixOutput(audioTracks: compAudioTracks, audioSettings: pcmSettings)
                mixed.audioMix = built.audioMix
                aOut = mixed
            } else {
                aOut = AVAssetReaderTrackOutput(track: firstAudio, outputSettings: pcmSettings)
            }
            aOut.alwaysCopiesSampleData = false

            let aacSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: audioBitrate
            ]
            let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: aacSettings)
            aIn.expectsMediaDataInRealTime = false

            guard dedicatedAudioReader.canAdd(aOut), writer.canAdd(aIn) else {
                throw VideoExporterError.writerFailed(tr("Čtení audio stopy selhalo."))
            }
            dedicatedAudioReader.add(aOut)
            writer.add(aIn)
            audioReader = dedicatedAudioReader
            audioOutput = aOut
            audioInput = aIn
        }

        let pump = ReaderWriterPump(
            reader: reader,
            audioReader: audioReader,
            writer: writer,
            videoOutput: videoOutput,
            videoInput: videoInput,
            audioOutput: audioOutput,
            audioInput: audioInput,
            totalDuration: built.totalDuration,
            onProgress: onProgress
        )

        try await withTaskCancellationHandler {
            try await pump.run()
        } onCancel: {
            pump.cancel()
        }
    }

    private static func moveReplacingDestination(from tempURL: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: destinationURL.path) {
                _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: destinationURL)
            }
        } catch {
            throw VideoExporterError.failedToMoveOutput(error.localizedDescription)
        }
    }
}

/// Decode original (unscaled) media and use sample-rate conversion for natural varispeed.
/// This avoids AVAssetReader's scaled-audio time-pitch buffering and keeps memory bounded.
private enum VarispeedAudioRenderer {
    private static let sampleRate = 48_000.0

    static func render(clips: [VideoClip], built: BuiltComposition, to url: URL) async throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: true)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: true)
        for (index, clip) in clips.enumerated() {
            try Task.checkCancellation()
            let targetRange = built.videoComposition.instructions[index].timeRange
            let clipStart = AVAudioFramePosition((targetRange.start.seconds * sampleRate).rounded())
            let clipEnd = AVAudioFramePosition((targetRange.end.seconds * sampleRate).rounded())
            try writeSilence(until: clipStart, into: file, format: format)
            let asset = AVURLAsset(url: clip.url)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if clip.originalAudioVolume > 0, let track = audioTracks.first {
                let videoTracks = try await asset.loadTracks(withMediaType: .video)
                let videoRange = try await videoTracks[0].load(.timeRange)
                let sourceStartTime = CMTime(seconds: max(videoRange.start.seconds, clip.trimStart), preferredTimescale: 600)
                let sourceEndTime = CMTime(seconds: min(videoRange.end.seconds, clip.trimEnd), preferredTimescale: 600)
                let sourceStart = sourceStartTime.seconds
                let trim = CMTimeRange(start: sourceStartTime, end: sourceEndTime)
                let available = try await track.load(.timeRange)
                let range = trim.intersection(available)
                if range.isValid, !range.isEmpty, range.duration.seconds > 0 {
                    let lead = AVAudioFramePosition(((range.start.seconds - sourceStart) / clip.effectivePlaybackRate * sampleRate).rounded())
                    try writeSilence(until: min(clipEnd, clipStart + lead), into: file, format: format)
                    let intendedFrames = AVAudioFramePosition((range.duration.seconds / clip.effectivePlaybackRate * sampleRate).rounded())
                    let audioEnd = min(clipEnd, file.length + intendedFrames)
                    try renderTrack(track, asset: asset, range: range, rate: clip.effectivePlaybackRate,
                                    until: audioEnd, into: file, format: format)
                }
            }
            try writeSilence(until: clipEnd, into: file, format: format)
        }
    }

    private static func renderTrack(_ track: AVAssetTrack, asset: AVAsset, range: CMTimeRange, rate: Double,
                                    until audioEnd: AVAudioFramePosition, into file: AVAudioFile, format: AVAudioFormat) throws {
        let input = try VarispeedPCMInput(track: track, asset: asset, range: range, rate: rate)
        defer { input.cancel() }
        guard let converter = AVAudioConverter(from: input.format, to: format),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
            throw VideoExporterError.readerFailed(tr("Nelze spustit čtení."))
        }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        while file.length < audioEnd {
            try Task.checkCancellation()
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { count, state in
                input.nextBuffer(maxFrames: count, state: state)
            }
            if let error = input.error ?? error { throw VideoExporterError.readerFailed(error.localizedDescription) }
            guard status != .error else { throw VideoExporterError.readerFailed(tr("Čtení audio stopy selhalo.")) }
            let remaining = AVAudioFrameCount(min(AVAudioFramePosition(output.frameCapacity), audioEnd - file.length))
            if output.frameLength > remaining { output.frameLength = remaining }
            if output.frameLength > 0 { try file.write(from: output) }
            if status == .endOfStream { break }
        }
        // Only sample rounding is tolerated; never replace a missing source tail with silence.
        if audioEnd - file.length > 64 {
            throw VideoExporterError.readerFailed(tr("Čtení audio stopy selhalo."))
        }
    }

    private static func writeSilence(until frame: AVAudioFramePosition, into file: AVAudioFile, format: AVAudioFormat) throws {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else { return }
        while file.length < frame {
            try Task.checkCancellation()
            buffer.frameLength = AVAudioFrameCount(min(4096, frame - file.length))
            let audioBuffer = buffer.mutableAudioBufferList.pointee.mBuffers
            memset(audioBuffer.mData, 0, Int(audioBuffer.mDataByteSize))
            try file.write(from: buffer)
        }
    }
}

// AVAudioConverter invokes its input block synchronously. This object is created,
// consumed and cancelled by one renderer operation; it is never shared between exports.
private final class VarispeedPCMInput: @unchecked Sendable {
    let format: AVAudioFormat
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let range: CMTimeRange
    private var current: CMSampleBuffer?
    private var currentOffset = 0
    private var currentEnd = 0
    private var retainedInput: AVAudioPCMBuffer?
    private var nextSourceFrame: Int64
    private let sourceEndFrame: Int64
    private var reachedEnd = false
    private(set) var error: NSError?

    init(track: AVAssetTrack, asset: AVAsset, range: CMTimeRange, rate: Double) throws {
        self.range = range
        nextSourceFrame = Int64((range.start.seconds * 48_000).rounded())
        sourceEndFrame = Int64((range.end.seconds * 48_000).rounded())
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000 * rate, channels: 2, interleaved: true)!
        reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        if !reader.startReading() { throw reader.error ?? NSError(domain: "VarispeedPCM", code: 1) }
    }

    func cancel() { reader.cancelReading() }

    func nextBuffer(maxFrames: AVAudioPacketCount, state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        while current == nil || currentOffset >= currentEnd {
            if reachedEnd {
                return silence(maxFrames: maxFrames, until: sourceEndFrame, state: state)
            }
            guard let sample = output.copyNextSampleBuffer() else {
                error = reader.error as NSError?
                reachedEnd = true
                if error != nil { state.pointee = .endOfStream; return nil }
                continue
            }
            current = sample
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard pts.isFinite else {
                error = NSError(domain: "VarispeedPCM", code: 4)
                state.pointee = .endOfStream
                return nil
            }
            currentOffset = max(0, Int(nextSourceFrame - Int64((pts * 48_000).rounded())))
            currentEnd = min(CMSampleBufferGetNumSamples(sample), Int(((range.end.seconds - pts) * 48_000).rounded()))
        }
        guard let current, let block = CMSampleBufferGetDataBuffer(current) else {
            error = NSError(domain: "VarispeedPCM", code: 2)
            state.pointee = .endOfStream
            return nil
        }
        let bufferFrame = Int64((CMSampleBufferGetPresentationTimeStamp(current).seconds * 48_000).rounded()) + Int64(currentOffset)
        if bufferFrame > nextSourceFrame {
            return silence(maxFrames: maxFrames, until: min(bufferFrame, sourceEndFrame), state: state)
        }
        let count = min(Int(maxFrames), currentEnd - currentOffset)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else {
            error = NSError(domain: "VarispeedPCM", code: 3)
            state.pointee = .endOfStream
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(count)
        let audioBuffer = buffer.mutableAudioBufferList.pointee.mBuffers
        let status = CMBlockBufferCopyDataBytes(block, atOffset: currentOffset * 8, dataLength: count * 8,
                                               destination: audioBuffer.mData!)
        if status != noErr {
            error = NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            state.pointee = .endOfStream
            return nil
        }
        currentOffset += count
        nextSourceFrame += Int64(count)
        retainedInput = buffer
        state.pointee = .haveData
        return buffer
    }

    private func silence(maxFrames: AVAudioPacketCount, until end: Int64,
                         state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        let count = min(Int64(maxFrames), end - nextSourceFrame)
        guard count > 0 else { state.pointee = .endOfStream; return nil }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else {
            error = NSError(domain: "VarispeedPCM", code: 5)
            state.pointee = .endOfStream
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(count)
        let audioBuffer = buffer.mutableAudioBufferList.pointee.mBuffers
        memset(audioBuffer.mData, 0, Int(audioBuffer.mDataByteSize))
        nextSourceFrame += count
        retainedInput = buffer
        state.pointee = .haveData
        return buffer
    }
}

private final class UncheckedExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) {
        self.session = session
    }
}

private final class ReaderWriterPump: @unchecked Sendable {
    private let reader: AVAssetReader
    private let audioReader: AVAssetReader?
    private let writer: AVAssetWriter
    private let videoOutput: AVAssetReaderOutput
    private let videoInput: AVAssetWriterInput
    private let audioOutput: AVAssetReaderOutput?
    private let audioInput: AVAssetWriterInput?
    private let totalDuration: Double
    private let onProgress: @Sendable (Double) -> Void

    private let videoQueue = DispatchQueue(label: "com.localiobvideo.export.video")
    private let audioQueue = DispatchQueue(label: "com.localiobvideo.export.audio")
    private let stateLock = NSLock()

    private var isCancelled = false
    private var videoFinished = false
    private var audioFinished = false
    private var capturedError: Error?
    private var continuation: CheckedContinuation<Void, Error>?
    private var didResume = false
    private var lastReportedProgress: Double = -1

    init(
        reader: AVAssetReader,
        audioReader: AVAssetReader?,
        writer: AVAssetWriter,
        videoOutput: AVAssetReaderOutput,
        videoInput: AVAssetWriterInput,
        audioOutput: AVAssetReaderOutput?,
        audioInput: AVAssetWriterInput?,
        totalDuration: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) {
        self.reader = reader
        self.audioReader = audioReader
        self.writer = writer
        self.videoOutput = videoOutput
        self.videoInput = videoInput
        self.audioOutput = audioOutput
        self.audioInput = audioInput
        self.totalDuration = max(0.05, totalDuration)
        self.onProgress = onProgress
        self.audioFinished = (audioInput == nil)
    }

    func run() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            stateLock.lock()
            if isCancelled {
                stateLock.unlock()
                cont.resume(throwing: VideoExporterError.cancelled)
                return
            }
            self.continuation = cont
            stateLock.unlock()

            guard writer.startWriting() else {
                let message = writer.error?.localizedDescription ?? tr("Nelze spustit zápis.")
                failAndResume(with: VideoExporterError.writerFailed(message))
                return
            }

            guard reader.startReading() else {
                writer.cancelWriting()
                let message = reader.error?.localizedDescription ?? tr("Nelze spustit čtení.")
                failAndResume(with: VideoExporterError.readerFailed(message))
                return
            }

            if let audioReader, !audioReader.startReading() {
                reader.cancelReading()
                writer.cancelWriting()
                failAndResume(with: VideoExporterError.readerFailed(audioReader.error?.localizedDescription ?? tr("Nelze spustit čtení.")))
                return
            }
            writer.startSession(atSourceTime: .zero)

            let group = DispatchGroup()

            group.enter()
            videoInput.requestMediaDataWhenReady(on: videoQueue) { [weak self] in
                guard let self else { return }
                self.pumpVideo(group: group)
            }

            if audioOutput != nil, let audioInput {
                group.enter()
                audioInput.requestMediaDataWhenReady(on: audioQueue) { [weak self] in
                    guard let self, let output = self.audioOutput, let input = self.audioInput else { return }
                    self.pumpAudio(output: output, input: input, group: group)
                }
            }

            group.notify(queue: .global(qos: .userInitiated)) { [weak self] in
                self?.completeExport()
            }
        }
    }

    func cancel() {
        stateLock.lock()
        let alreadyCancelled = isCancelled
        isCancelled = true
        stateLock.unlock()

        if !alreadyCancelled {
            reader.cancelReading()
            audioReader?.cancelReading()
            writer.cancelWriting()
            // Readiness callbacks may stop after cancelWriting; do not depend on their group.leave.
            failAndResume(with: VideoExporterError.cancelled)
        }
    }

    private func pumpVideo(group: DispatchGroup) {
        while videoInput.isReadyForMoreMediaData {
            if shouldStop() {
                finishVideoInput(group: group)
                return
            }

            if let sampleBuffer = videoOutput.copyNextSampleBuffer() {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
                if pts.isFinite {
                    let fraction = max(0, min(0.99, pts / totalDuration))
                    reportProgressIfNeeded(fraction)
                }

                if !videoInput.append(sampleBuffer) {
                    let err = writer.error.map { VideoExporterError.writerFailed($0.localizedDescription) }
                        ?? VideoExporterError.writerFailed(tr("Zápis video snímku selhal."))
                    recordErrorAndAbort(err)
                    finishVideoInput(group: group)
                    return
                }
            } else {
                if reader.status == .failed {
                    let err = reader.error.map { VideoExporterError.readerFailed($0.localizedDescription) }
                        ?? VideoExporterError.readerFailed(tr("Čtení video snímku selhalo."))
                    recordErrorAndAbort(err)
                }
                finishVideoInput(group: group)
                return
            }
        }
    }

    private func pumpAudio(output: AVAssetReaderOutput, input: AVAssetWriterInput, group: DispatchGroup) {
        while input.isReadyForMoreMediaData {
            if shouldStop() {
                finishAudioInput(input: input, group: group)
                return
            }

            if let sampleBuffer = output.copyNextSampleBuffer() {
                if !input.append(sampleBuffer) {
                    let err = writer.error.map { VideoExporterError.writerFailed($0.localizedDescription) }
                        ?? VideoExporterError.writerFailed(tr("Zápis audio vzorku selhal."))
                    recordErrorAndAbort(err)
                    finishAudioInput(input: input, group: group)
                    return
                }
            } else {
                if audioReader?.status == .failed {
                    let err = audioReader?.error.map { VideoExporterError.readerFailed($0.localizedDescription) }
                        ?? VideoExporterError.readerFailed(tr("Čtení audio stopy selhalo."))
                    recordErrorAndAbort(err)
                }
                finishAudioInput(input: input, group: group)
                return
            }
        }
    }

    private func finishVideoInput(group: DispatchGroup) {
        stateLock.lock()
        let already = videoFinished
        videoFinished = true
        stateLock.unlock()

        if !already {
            videoInput.markAsFinished()
            group.leave()
        }
    }

    private func finishAudioInput(input: AVAssetWriterInput, group: DispatchGroup) {
        stateLock.lock()
        let already = audioFinished
        audioFinished = true
        stateLock.unlock()

        if !already {
            input.markAsFinished()
            group.leave()
        }
    }

    private func shouldStop() -> Bool {
        stateLock.lock()
        let stop = isCancelled || capturedError != nil
        stateLock.unlock()
        return stop
    }

    private func recordErrorAndAbort(_ error: Error) {
        stateLock.lock()
        if capturedError == nil {
            capturedError = error
        }
        let failure = capturedError ?? error
        stateLock.unlock()
        reader.cancelReading()
        audioReader?.cancelReading()
        writer.cancelWriting()
        // A failed writer can stop both readiness callbacks just like cancellation.
        failAndResume(with: failure)
    }

    private func reportProgressIfNeeded(_ fraction: Double) {
        stateLock.lock()
        let shouldReport = (fraction - lastReportedProgress) >= 0.01 || fraction >= 0.99
        if shouldReport {
            lastReportedProgress = fraction
        }
        stateLock.unlock()

        if shouldReport {
            onProgress(fraction)
        }
    }

    private func completeExport() {
        stateLock.lock()
        let cancelled = isCancelled
        let err = capturedError
        stateLock.unlock()

        if cancelled {
            writer.cancelWriting()
            failAndResume(with: VideoExporterError.cancelled)
            return
        }

        if let err {
            writer.cancelWriting()
            failAndResume(with: err)
            return
        }

        writer.finishWriting { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let nowCancelled = self.isCancelled
            self.stateLock.unlock()

            if nowCancelled {
                self.failAndResume(with: VideoExporterError.cancelled)
            } else if self.writer.status == .completed {
                self.succeedAndResume()
            } else {
                let message = self.writer.error?.localizedDescription ?? tr("Dokončení zápisu selhalo.")
                self.failAndResume(with: VideoExporterError.writerFailed(message))
            }
        }
    }

    private func succeedAndResume() {
        stateLock.lock()
        guard !didResume, let cont = continuation else {
            stateLock.unlock()
            return
        }
        didResume = true
        continuation = nil
        stateLock.unlock()
        cont.resume()
    }

    private func failAndResume(with error: Error) {
        stateLock.lock()
        guard !didResume, let cont = continuation else {
            stateLock.unlock()
            return
        }
        didResume = true
        continuation = nil
        stateLock.unlock()
        cont.resume(throwing: error)
    }
}
