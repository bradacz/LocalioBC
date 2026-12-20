import AVFoundation
import Foundation
import XCTest
import os
@testable import LocalioBC

private let publicTrack = """
{"id":"trk_01","title":{"en":"Ocean","cs":"Oceán"},"genre":"ambient","mood":"warm","vocal_mode":"instrumental",
 "duration_sec":30,"bpm":92,"tags":["sea"],"voiceover_safe":true,"recommended_ducking_db":-14,
 "platforms_supported":["linkedin"],"favorite":true,
 "rights":{"scope":"social_media_sharing","free_for_social":true,"ai_act_art50_marked":true,
 "model_revision":"model","exclusive":false,"indemnity":false}}
"""

private let ownTrack = """
{"id":"trk_02","workspaceId":"test","projectId":"localiobc","title":"My track","genre":"pop","mood":"warm",
 "vocalMode":"vocals","voice":"duet","bpm":108,"durationSec":15,"favorite":false,"voiceoverSafe":false,
 "visibility":"project_private","userApproved":false,"rightsStatus":"active","modelRevision":"model"}
"""

final class LocalioSoundAPITests: XCTestCase {
    @MainActor
    func testDownloadedAudioDrivesActualPreviewAndLocalMP4Duration() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let wav = directory.appendingPathComponent("audio.wav")
        let input = directory.appendingPathComponent("camera.mov")
        let output = directory.appendingPathComponent("result.mp4")
        do {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 72_000))
            buffer.frameLength = 72_000
            let samples = try XCTUnwrap(buffer.floatChannelData?[0])
            for frame in 0..<72_000 { samples[frame] = Float(0.25 * sin(Double(frame) * .pi / 30)) }
            let file = try AVAudioFile(forWriting: wav, settings: format.settings)
            try file.write(from: buffer)
        }
        let data = try Data(contentsOf: wav)
        let api = mock { request in
            XCTAssertEqual(request.httpMethod, "GET")
            if request.url?.lastPathComponent == "audio" {
                XCTAssertEqual(request.params, ["download": "1"])
                return Reply(data, type: "audio/wav")
            }
            return Reply(#"{"items":[\#(publicTrack)],"total":1}"#)
        }
        let page = try await api.tracks(SoundFilter())
        let track = try XCTUnwrap(page.items.first)
        let music = try await api.downloadMusic(track)
        XCTAssertEqual(track.duration, 30)
        XCTAssertEqual(music.duration, 1.5, accuracy: 0.001)
        try await TestMediaFactory.writeFourQuadrantVideo(to: input, naturalSize: CGSize(width: 320, height: 180),
            durationSeconds: 2, fps: 30, preferredTransform: .identity, includeAudio: true, audioFrequency: 440)
        let editor = EditorViewModel()
        await editor.addVideos(from: [input])
        let clip = try XCTUnwrap(editor.selectedClip)
        // Avoid user preferences affecting the isolated test.
        var local = music
        local.isShared = false
        editor.applyMusic(local, to: clip.id, matchVideo: true, muteOriginal: true)
        XCTAssertNil(editor.errorMessage)
        let item = try await CompositionBuilder.buildPreviewPlayerItem(clips: editor.clips, settings: editor.settings)
        let duration = try await item.asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1.5, accuracy: 0.002)
        XCTAssertEqual(item.audioMix?.inputParameters.count, 1)
        _ = try await VideoExporter.export(clips: editor.clips, settings: editor.settings, to: output) { _ in }
        let rendered = try await VideoInspector.loadClip(from: output)
        XCTAssertEqual(rendered.durationSeconds, 1.5, accuracy: 0.04)
        XCTAssertTrue(rendered.hasAudio)
    }

    func testAnonymousCatalogUsesFullFilterAndPreservesLicensing() async throws {
        let api = mock(guest: true) { request in
            XCTAssertEqual(request.url?.path, "/api/v1/library/tracks")
            XCTAssertNil(request.value(forHTTPHeaderField: "X-Api-Key"))
            let query = request.url!.query!
            XCTAssertTrue(query.contains("q=C%2B%2B%20%26%20sea"))
            XCTAssertEqual(request.params, [
                "q": "C++ & sea", "genre": "ambient", "vocal": "instrumental", "platform": "linkedin",
                "bpm_min": "90", "bpm_max": "110", "duration": "30", "voiceover_safe": "true",
                "limit": "24", "cursor": "24", "playable": "1"
            ])
            return Reply(#"{"items":[\#(publicTrack)],"total":53,"next_cursor":48,"chart_ids":["trk_01"]}"#)
        }
        let filter = SoundFilter(query: "C++ & sea", genre: "ambient", vocal: "instrumental", platform: "linkedin",
                                 bpmMin: 90, bpmMax: 110, duration: 30, voiceoverSafe: true)
        let page = try await api.tracks(filter, cursor: 24)
        XCTAssertEqual(page.nextCursor, 48)
        XCTAssertEqual(page.total, 53)
        XCTAssertEqual(page.chartIDs, ["trk_01"])
        let track = try XCTUnwrap(page.items.first)
        XCTAssertTrue(["Ocean", "Oceán"].contains(track.title))
        XCTAssertEqual(track.scope, "social_media_sharing")
        XCTAssertTrue(track.freeForSocial && track.aiMarked && !track.exclusive && !track.indemnity)
        XCTAssertEqual(track.duckingDB, -14)
        XCTAssertEqual(track.platforms, ["linkedin"])
        XCTAssertNil(track.projectID)
        do {
            _ = try await api.audio(track, preview: false)
            XCTFail("Guests must not request full masters")
        } catch { XCTAssertEqual(error as? SoundAPIError, .keyRequired) }
    }

    func testOwnTracksSkipEmptyFilteredPagesAndKeepSharingExplicit() async throws {
        let api = mock { request in
            if request.httpMethod == "GET" {
                XCTAssertEqual(request.params["own"], "1")
                XCTAssertEqual(request.params["bpmMin"], "80")
                XCTAssertNil(request.params["projectId"])
                if request.params["cursor"] == "0" {
                    let rejected = ownTrack.replacingOccurrences(of: "My track", with: "Other")
                    return Reply(#"{"total":25,"nextCursor":24,"items":[\#(rejected)]}"#)
                }
                XCTAssertEqual(request.params["cursor"], "24")
                return Reply(#"{"total":25,"nextCursor":null,"items":[\#(ownTrack)]}"#)
            }
            XCTAssertEqual(request.httpMethod, "PATCH")
            XCTAssertEqual(request.url?.path, "/api/v1/music/tracks/trk_02")
            let body = try request.object()
            if body["favorite"] != nil {
                XCTAssertEqual(body as? [String: Bool], ["favorite": true])
                return Reply(#"{"track":\#(ownTrack)}"#)
            }
            XCTAssertEqual(body as? [String: Bool], ["user_approved": true])
            let shared = ownTrack.replacingOccurrences(of: "project_private", with: "social_library")
            return Reply(#"{"track":\#(shared)}"#)
        }
        let page = try await api.tracks(SoundFilter(query: "my", bpmMin: 80), source: .own)
        let track = try XCTUnwrap(page.items.first)
        XCTAssertNil(page.nextCursor)
        XCTAssertTrue(track.isOwn && !track.isShared)
        XCTAssertEqual(track.projectID, "localiobc")
        XCTAssertEqual(track.voice, "duet")
        try await api.setFavorite(track, favorite: true)
        let shared = try await api.setShared(track, shared: true)
        XCTAssertTrue(shared.isShared)
    }

    func testRecommendationsResolveMetadataAndUseDistinctProjectEndpoint() async throws {
        let api = mock { request in
            if request.httpMethod == "GET" {
                XCTAssertEqual(request.url?.path, "/api/v1/library/tracks/trk_01")
                return Reply(#"{"track":\#(publicTrack)}"#)
            }
            let input = try request.object()
            XCTAssertEqual(input["durationSec"] as? Double, 7.5)
            if request.url?.path == "/api/v1/music/recommendations" {
                XCTAssertEqual(input["projectId"] as? String, "localiobc")
                XCTAssertEqual(input["style"] as? String, "pop")
                return Reply(#"{"recommendations":[{"track":\#(ownTrack),"score":77,"reasons":["Owned"]}]}"#)
            }
            XCTAssertEqual(input["bpm"] as? Double, 100)
            XCTAssertEqual(request.params["playable"], "1")
            return Reply(#"{"recommendations":[{"track":\#(publicTrack),"score":51,"reasons":["Safe"],"mix_preset":{"ducking_db":0}}]}"#)
        }
        let filter = SoundFilter(genre: "pop", bpmMin: 90, bpmMax: 110)
        let publicItems = try await api.recommendations(filter, duration: 7.5, hasSpeech: false)
        XCTAssertEqual(publicItems.first?.score, 51)
        XCTAssertEqual(publicItems.first?.reasons, ["Safe"])
        XCTAssertEqual(publicItems.first?.duckingDB, -14)
        let project = try await api.projectRecommendations(filter, projectID: "localiobc", duration: 7.5, hasSpeech: true)
        XCTAssertEqual(project.first?.id, "trk_02")
        XCTAssertEqual(project.first?.score, 77)
    }

    func testGenresLibraryFavoritesAndUsageReceipt() async throws {
        let api = mock { request in
            switch request.url?.lastPathComponent {
            case "genres":
                return Reply(#"{"genres":[{"id":"pop","label":{"en":"Pop","cs":"Pop"},"total_tracks":4}]}"#)
            case "favorites":
                return Reply(#"{"items":[\#(publicTrack)],"total":1,"next_cursor":null}"#)
            case "trk_01":
                XCTAssertEqual(request.httpMethod, "DELETE")
                return Reply(#"{"track_id":"trk_01","favorite":false}"#)
            default:
                XCTAssertEqual(try request.object() as? [String: String], [
                    "track_id": "trk_01", "event": "attached", "draft_id": "opaque", "platform": "linkedin"
                ])
                return Reply(#"{"receipt_id":"rcpt_1"}"#, status: 201)
            }
        }
        let list = try await api.genres()
        XCTAssertEqual(list.first?.total, 4)
        let favorites = try await api.tracks(SoundFilter(), source: .favorites)
        let track = try XCTUnwrap(favorites.items.first)
        try await api.setFavorite(track, favorite: false)
        let receipt = try await api.usage(trackID: track.id, event: .attached, draftID: "opaque", platform: "linkedin")
        XCTAssertEqual(receipt, "rcpt_1")
    }

    func testGenerationSendsIdempotentRequestAndSupportsPollingAndCancellation() async throws {
        let api = mock { request in
            switch request.url?.lastPathComponent {
            case "credits":
                return Reply(#"{"workspaceId":"w","balance":3,"unlimited":false,"subscription":{"planId":"pro"},"unitCosts":{"musicDraftCredits":1}}"#)
            case "providers":
                return Reply(#"{"providers":[{"id":"id","name":"Name","models":["test"],"creditCost":1}]}"#)
            case "lyrics":
                XCTAssertEqual(try request.object()["voice"] as? String, "duet")
                return Reply(#"{"lyrics":"Flying high"}"#)
            case "generations":
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "retry-stable")
                let input = try request.object()
                XCTAssertEqual(input["projectId"] as? String, "localiobc")
                XCTAssertEqual(input["lyrics"] as? String, "Flying high")
                XCTAssertEqual(input["instruments"] as? [String], ["violin"])
                return Reply(#"{"jobId":"job_1","reservedCredits":1,"state":"queued"}"#, status: 202)
            case "job_1":
                return Reply(#"{"jobId":"job_1","state":"running","phase":"generating_audio","pollAfterMs":1500}"#)
            default:
                XCTAssertEqual(request.url?.path, "/api/v1/music/jobs/job_1/cancel")
                XCTAssertEqual(request.httpMethod, "POST")
                return Reply(#"{"jobId":"job_1","state":"cancelled","refundedCredits":1}"#)
            }
        }
        let credits = try await api.credits()
        XCTAssertEqual(credits.workspaceID, "w")
        XCTAssertEqual(credits.draftCost, 1)
        XCTAssertEqual(credits.planID, "pro")
        let providers = try await api.providers()
        XCTAssertEqual(providers.first?.models, ["test"])
        var input = SoundGeneration(voice: "duet", instruments: ["violin"])
        input.lyrics = try await api.lyrics(input)
        let accepted = try await api.generate(input, idempotencyKey: "retry-stable")
        XCTAssertEqual(accepted.reservedCredits, 1)
        let current = try await api.job(accepted.id)
        XCTAssertEqual(current.pollAfterMs, 1500)
        let cancelled = try await api.cancel(current.id)
        XCTAssertEqual(cancelled.state, "cancelled")
    }

    func testAudioDownloadUsesOnlyLocalioSoundAndCleansUpTemporaryMedia() async throws {
        let bytes = Data("RIFF....WAVE".utf8) + Data(repeating: 0, count: 128)
        let api = mock { request in
            if request.url?.lastPathComponent == "audio" {
                if request.params == ["preview": "1"] { return Reply("{}", status: 415) }
                XCTAssertEqual(request.params, ["download": "1"])
                return Reply(bytes, type: "audio/wav")
            }
            return Reply(#"{"track":\#(publicTrack)}"#)
        }
        let track = try await api.track("trk_01")
        let file = try await api.audio(track, preview: false)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(file.pathExtension, "wav")
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        do {
            _ = try await api.audio(track, preview: true)
            XCTFail("A failed preview must never fall back to downloading the full track")
        } catch { XCTAssertEqual(error as? SoundAPIError, .rejected(415)) }
    }

    func testRemoteMixAndSignedDownload() async throws {
        let video = Data("....ftyp".utf8) + Data(repeating: 0, count: 100)
        let api = mock { request in
            switch request.url?.lastPathComponent {
            case "sources":
                XCTAssertEqual(request.params, ["projectId": "clip"])
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "video/mp4")
                XCTAssertEqual(try request.bodyBytes(), video)
                return Reply(#"{"sourceVideoId":"vid_01"}"#, status: 201)
            case "exports":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Idempotency-Key"), "export-key")
                let input = try request.object()
                XCTAssertEqual(input["sourceVideoId"] as? String, "vid_01")
                XCTAssertEqual(input["duckingDb"] as? Double, -14)
                XCTAssertEqual(input["musicOffsetSec"] as? Double, 1.5)
                return Reply(#"{"exportId":"exp_01","state":"queued"}"#, status: 202)
            case "exp_01":
                return Reply(#"{"exportId":"exp_01","state":"ready","signedMp4Url":"/api/v1/assets/download?token=test.only"}"#)
            default:
                XCTAssertEqual(request.url?.path, "/api/v1/assets/download")
                XCTAssertEqual(request.params, ["token": "test.only"])
                return Reply(video, type: "video/mp4")
            }
        }
        let uploadID = try await api.uploadVideo(video, projectID: "clip")
        let started = try await api.createExport(projectID: "clip", trackID: "trk_01", sourceVideoID: uploadID,
                                                draftID: "opaque", revision: "r1", duckingDB: -14, offset: 1.5,
                                                hasSpeech: true, idempotencyKey: "export-key")
        let result = try await api.exportStatus(started.id)
        let file = try await api.downloadVideo(XCTUnwrap(result.signedURL))
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(file.pathExtension, "mp4")
        XCTAssertEqual(try Data(contentsOf: file), video)
    }

    func testRejectsUntrustedAssetURLsAndInvalidHeadersBeforeAnyRequest() async throws {
        let api = mock { _ in
            XCTFail("Unsafe request reached the transport")
            return Reply("{}")
        }
        for link in ["https://untrusted.invalid/api/v1/assets/download?token=x", "//untrusted.invalid/api/v1/assets/download?token=x",
                     "http://localiosound.com/api/v1/assets/download?token=x", "/api/v1/assets/download?token=x&token=y",
                     "/api/v1/music/tracks?token=x"] {
            do {
                _ = try await api.downloadVideo(link)
                XCTFail("Expected link rejection")
            } catch { XCTAssertEqual(error as? SoundAPIError, .invalidResponse) }
        }
        do {
            _ = try await api.track("../secrets")
            XCTFail("Path traversal must fail")
        } catch { XCTAssertEqual(error as? SoundAPIError, .invalidRequest) }
        do {
            _ = try await api.generate(SoundGeneration(), idempotencyKey: "invalid\r\nheader")
            XCTFail("Header injection must fail")
        } catch { XCTAssertEqual(error as? SoundAPIError, .invalidRequest) }
    }

    func testNoCredentialsOrServerDetailsInErrorsAndBoundedResponses() async throws {
        let api = mock { request in
            if request.url?.lastPathComponent == "credits" {
                return Reply(#"{"error":"missing_scope","message":"secret"}"#, status: 403)
            }
            if request.url?.lastPathComponent == "genres" {
                return Reply("", status: 302, headers: ["Location": "https://untrusted.invalid"])
            }
            return Reply(Data(count: 4 * 1_048_576 + 1), type: "application/json")
        }
        do {
            _ = try await api.credits()
            XCTFail("Expected denied scope")
        } catch {
            XCTAssertEqual(error as? SoundAPIError, .scope)
            XCTAssertFalse(error.localizedDescription.contains("secret"))
        }
        do {
            _ = try await api.genres()
            XCTFail("Redirect is not a valid response")
        } catch { XCTAssertEqual(error as? SoundAPIError, .invalidResponse) }
        do {
            _ = try await api.tracks(SoundFilter())
            XCTFail("Large metadata response must be rejected")
        } catch { XCTAssertEqual(error as? SoundAPIError, .tooLarge) }
    }

    func testInvalidAudioAndLargeDeclaredDownloadsNeverBecomeLocalFiles() async throws {
        let api = mock { request in
            if request.url?.lastPathComponent == "download" {
                return Reply("", headers: ["Content-Type": "video/mp4", "Content-Length": "104857601"])
            }
            if request.url?.lastPathComponent == "audio" {
                return Reply(Data(repeating: 0, count: 100), type: "audio/wav")
            }
            return Reply(#"{"track":\#(publicTrack)}"#)
        }
        let track = try await api.track("trk_01")
        do {
            _ = try await api.audio(track, preview: false)
            XCTFail("A MIME label is insufficient evidence of an audio file")
        } catch { XCTAssertEqual(error as? SoundAPIError, .invalidResponse) }
        do {
            _ = try await api.downloadVideo("/api/v1/assets/download?token=test.only")
            XCTFail("Declared response larger than 100 MiB must be rejected")
        } catch { XCTAssertEqual(error as? SoundAPIError, .tooLarge) }
    }

    func testCancelledRequestCompletesEvenIfServerDoesNotRespond() async throws {
        let (started, signal) = AsyncStream<Void>.makeStream()
        let api = mock { _ in
            signal.yield()
            signal.finish()
            return Reply("", status: 0)
        }
        let task = Task { try await api.credits() }
        for await _ in started { break }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancellation must interrupt a pending request")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    private func mock(guest: Bool = false, handler: @escaping SoundMock.Handler) -> LocalioSoundAPI {
        let id = UUID().uuidString
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SoundMock.self]
        config.httpAdditionalHeaders = ["Test-Id": id]
        let key = guest ? "" : "lsk_" + id
        SoundMock.handlers.withLock { handlers in
            handlers[id] = { request in
                XCTAssertEqual(request.url?.scheme, "https")
                XCTAssertEqual(request.url?.host, "localiosound.com")
                XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
                if !guest {
                    XCTAssertEqual(request.value(forHTTPHeaderField: "X-Api-Key"), key)
                    XCTAssertFalse(request.url!.absoluteString.contains(key))
                }
                return try handler(request)
            }
        }
        addTeardownBlock { SoundMock.handlers.withLock { $0[id] = nil } }
        return LocalioSoundAPI(apiKey: key, configuration: config)
    }
}

private struct Reply: Sendable {
    let data: Data
    let status: Int
    let headers: [String: String]
    init(_ text: String, status: Int = 200, headers: [String: String] = [:]) {
        self.status = status
        data = Data(text.utf8)
        self.headers = headers
    }
    init(_ data: Data, type: String) {
        self.data = data
        status = 200
        headers = ["Content-Type": type]
    }
}

private final class SoundMock: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> Reply
    static let handlers = OSAllocatedUnfairLock(initialState: [String: Handler]())
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let id = try XCTUnwrap(request.value(forHTTPHeaderField: "Test-Id"))
            let handler = try XCTUnwrap(Self.handlers.withLock { $0[id] })
            let reply = try handler(request)
            if reply.status == 0 { return }
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                           httpVersion: "HTTP/1.1", headerFields: reply.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

private extension URLRequest {
    var params: [String: String] {
        let query = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
    }

    func bodyBytes() throws -> Data {
        if let httpBody { return httpBody }
        let stream = try XCTUnwrap(httpBodyStream)
        stream.open()
        defer { stream.close() }
        var result = Data()
        var bytes = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&bytes, maxLength: bytes.count)
            guard count > 0 else { break }
            result.append(contentsOf: bytes.prefix(count))
        }
        return result
    }

    func object() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: bodyBytes()) as? [String: Any])
    }
}
