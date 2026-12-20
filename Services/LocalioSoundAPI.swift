import Foundation
import Security

/// The key is supplied by the user. Browsing the public track list needs no
/// credential. All other permissions and subscriptions are checked by the API.
struct LocalioSoundAPI: Sendable {
    private let apiKey: String
    private let configuration: URLSessionConfiguration
    var isAuthenticated: Bool { !apiKey.isEmpty }

    init(apiKey: String = "", configuration: URLSessionConfiguration = .ephemeral) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = configuration.copy() as! URLSessionConfiguration
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 600
        self.configuration = config
    }

    // MARK: - Personal API key

    private static var credential: [String: Any] {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.localiobvideo.app"
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: bundleID + ".localiosound",
                kSecAttrAccount as String: "api-key"]
    }

    static func savedKey() throws -> String {
        var query = credential
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let bytes = item as? Data,
              let key = String(data: bytes, encoding: .utf8) else { throw SoundAPIError.keychain }
        return key
    }

    static func saveKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var query = credential
        if key.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw SoundAPIError.keychain }
            return
        }
        try checkKey(key)
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw SoundAPIError.keychain }
        } else if status != errSecSuccess {
            throw SoundAPIError.keychain
        }
    }

    private static func checkKey(_ key: String) throws {
        guard key.hasPrefix("lsk_"), (5...256).contains(key.utf8.count),
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw SoundAPIError.invalidKey }
    }

    // MARK: - Catalog and project music

    func tracks(_ filter: SoundFilter, source: SoundSource = .library, cursor: Int = 0) async throws -> SoundPage {
        var query = ["limit": "24"]
        query["duration"] = filter.duration.map(String.init)
        let path: String
        if source == .own {
            path = "music/tracks"
            query["own"] = "1"
            query["style"] = filter.genre
            query["bpmMin"] = filter.bpmMin.map(String.init)
            query["bpmMax"] = filter.bpmMax.map(String.init)
            if filter.ownFavoritesOnly { query["favorite"] = "true" }
        } else {
            path = source == .favorites ? "library/favorites" : "library/tracks"
            query["playable"] = "1"
            query["q"] = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
            query["genre"] = filter.genre
            query["vocal"] = filter.vocal
            query["platform"] = filter.platform
            query["bpm_min"] = filter.bpmMin.map(String.init)
            query["bpm_max"] = filter.bpmMax.map(String.init)
            query["voiceover_safe"] = filter.voiceoverSafe.map(String.init)
        }

        // Project search lacks the catalog's text, vocals and speech filters.
        // Skip empty filtered pages, keeping the server's cursor for pagination.
        var position = max(cursor, 0)
        while true {
            try Task.checkCancellation()
            query["cursor"] = String(position)
            var page: SoundPage = try await json(path, query: query, allowGuest: source == .library)
            if let next = page.nextCursor, next <= position || next >= page.total {
                throw SoundAPIError.invalidResponse
            }
            guard source == .own else { return page }
            let term = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
            page.items = page.items.filter { item in
                item.isOwn &&
                (filter.vocal.isEmpty || item.vocalMode == filter.vocal) &&
                (filter.voiceoverSafe == nil || filter.voiceoverSafe == item.voiceoverSafe) &&
                (term.isEmpty || [item.title, item.genre, item.mood].contains { $0.localizedCaseInsensitiveContains(term) })
            }
            guard page.items.isEmpty, let next = page.nextCursor else { return page }
            position = next
        }
    }

    func genres() async throws -> [SoundGenre] {
        struct Result: Decodable { let genres: [SoundGenre] }
        let result: Result = try await json("library/genres")
        return result.genres
    }

    func track(_ id: String) async throws -> SoundTrack {
        let result: TrackResult = try await json("library/tracks/" + identifier(id))
        return result.track
    }

    func ownTrack(_ id: String) async throws -> SoundTrack {
        let result: TrackResult = try await json("music/tracks/" + identifier(id))
        return result.track
    }

    private struct TrackResult: Decodable { let track: SoundTrack }

    func setFavorite(_ track: SoundTrack, favorite: Bool) async throws {
        if track.isOwn {
            _ = try await patch(track, fields: ["favorite": favorite])
        } else {
            struct Result: Decodable { let favorite: Bool }
            let result: Result = try await json("library/favorites/" + identifier(track.id), method: favorite ? "PUT" : "DELETE")
            guard result.favorite == favorite else { throw SoundAPIError.invalidResponse }
        }
    }

    func setShared(_ track: SoundTrack, shared: Bool) async throws -> SoundTrack {
        try await patch(track, fields: ["user_approved": shared])
    }

    private func patch(_ track: SoundTrack, fields: [String: Bool]) async throws -> SoundTrack {
        guard track.isOwn else { throw SoundAPIError.invalidRequest }
        let result: TrackResult = try await json("music/tracks/" + identifier(track.id), method: "PATCH",
                                                 body: JSONEncoder().encode(fields))
        return result.track
    }

    func recommendations(_ filter: SoundFilter, duration: Double, hasSpeech: Bool) async throws -> [SoundTrack] {
        var input: [String: Any] = ["durationSec": duration, "hasSpeech": hasSpeech,
                                    "genre": filter.genre, "mood": filter.mood, "vocalMode": filter.vocal,
                                    "platform": filter.platform, "prompt": filter.query]
        if let bpm = filter.bpmMin ?? filter.bpmMax {
            input["bpm"] = (Double(bpm) + Double(filter.bpmMax ?? bpm)) / 2
        }
        return try await recommendedTracks("library/recommendations", input: input, query: ["playable": "1"])
    }

    func projectRecommendations(_ filter: SoundFilter, projectID: String,
                                duration: Double, hasSpeech: Bool) async throws -> [SoundTrack] {
        try await recommendedTracks("music/recommendations", input: [
            "projectId": projectID, "style": filter.genre, "mood": filter.mood,
            "durationSec": duration, "hasSpeech": hasSpeech
        ])
    }

    private func recommendedTracks(_ path: String, input: [String: Any],
                                   query: [String: String] = [:]) async throws -> [SoundTrack] {
        struct Suggestion: Decodable {
            struct Mix: Decodable { let duckingDb: Double }
            let track: SoundTrack
            let score: Int
            let reasons: [String]
            let mixPreset: Mix?
        }
        struct Result: Decodable { let recommendations: [Suggestion] }
        let result: Result = try await json(path, method: "POST", query: query, body: encode(input))
        var items: [SoundTrack] = []
        for suggestion in result.recommendations {
            // Public suggestions omit favorite state. Project suggestions also
            // omit the public track's translated title and licensing fields.
            var item = suggestion.track
            if !item.isOwn { item = try await track(item.id) }
            item.score = suggestion.score
            item.reasons = suggestion.reasons
            // A no-speech suggestion uses 0 dB. Keep the track's speech preset available for later.
            if let mix = suggestion.mixPreset, mix.duckingDb < 0 { item.duckingDB = mix.duckingDb }
            items.append(item)
        }
        return items
    }

    func usage(trackID: String, event: SoundUsageEvent, draftID: String, platform: String? = nil) async throws -> String {
        struct Result: Decodable { let receiptId: String }
        var body = ["track_id": trackID, "event": event.rawValue, "draft_id": draftID]
        if let platform, !platform.isEmpty { body["platform"] = platform }
        let result: Result = try await json("library/usage", method: "POST", body: JSONEncoder().encode(body))
        return result.receiptId
    }

    // MARK: - Music generation

    func providers() async throws -> [SoundProvider] {
        struct Result: Decodable { let providers: [SoundProvider] }
        let result: Result = try await json("music/providers", allowGuest: true)
        return result.providers
    }

    func credits() async throws -> SoundCredits {
        try await json("music/credits")
    }

    func lyrics(_ input: SoundGeneration) async throws -> String {
        struct Result: Decodable { let lyrics: String }
        let body = try encode(["style": input.style, "mood": input.mood, "description": input.description,
                               "voice": input.voice, "durationSec": input.durationSec])
        let result: Result = try await json("music/lyrics", method: "POST", body: body)
        return result.lyrics
    }

    func generate(_ input: SoundGeneration, idempotencyKey: String) async throws -> SoundJob {
        try await json("music/generations", method: "POST", body: JSONEncoder().encode(input), idempotencyKey: idempotencyKey)
    }

    func job(_ id: String) async throws -> SoundJob {
        try await json("music/jobs/" + identifier(id))
    }

    func cancel(_ id: String) async throws -> SoundJob {
        try await json("music/jobs/" + identifier(id) + "/cancel", method: "POST")
    }

    // MARK: - Optional server-side MP4 mix

    func uploadVideo(_ data: Data, projectID: String, contentType: String = "video/mp4") async throws -> String {
        guard (32...40 * 1_048_576).contains(data.count) else { throw SoundAPIError.videoSize }
        let isVideo: Bool
        switch contentType {
        case "video/mp4", "video/quicktime":
            isVideo = data.dropFirst(4).starts(with: "ftyp".utf8)
        case "video/webm":
            isVideo = data.starts(with: [0x1a, 0x45, 0xdf, 0xa3])
        default: isVideo = false
        }
        guard isVideo, !projectID.isEmpty else {
            throw SoundAPIError.invalidRequest
        }
        struct Result: Decodable { let sourceVideoId: String }
        let result: Result = try await json("assets/sources", method: "POST", query: ["projectId": projectID],
                                             body: data, contentType: contentType)
        return result.sourceVideoId
    }

    func createExport(projectID: String, trackID: String, sourceVideoID: String, draftID: String,
                      revision: String, duckingDB: Double, offset: Double, hasSpeech: Bool,
                      idempotencyKey: String) async throws -> SoundExport {
        let body = try encode(["projectId": projectID, "trackId": trackID, "sourceVideoId": sourceVideoID,
                               "draftId": draftID, "draftRevision": revision, "duckingDb": duckingDB,
                               "musicOffsetSec": offset, "hasSpeech": hasSpeech])
        return try await json("music/exports", method: "POST", body: body, idempotencyKey: idempotencyKey)
    }

    func exportStatus(_ id: String) async throws -> SoundExport {
        try await json("music/exports/" + identifier(id))
    }

    // MARK: - Temporary media (the caller owns and removes the returned file)

    func audio(_ track: SoundTrack, preview: Bool) async throws -> URL {
        guard track.rightsStatus == "active" else { throw SoundAPIError.unavailable }
        let path = "library/tracks/" + (try identifier(track.id)) + "/audio"
        let request = try request(path, query: [preview ? "preview" : "download": "1"], allowGuest: preview)
        return try await media(request, video: false)
    }

    func downloadVideo(_ signedURL: String) async throws -> URL {
        // Never follow a server-supplied URL with a workspace key. Extract the
        // token from a known route and build a fresh request to the fixed API.
        guard let link = URLComponents(string: signedURL),
              (link.scheme == nil && link.host == nil) || (link.scheme == "https" && link.host == "localiosound.com"),
              link.user == nil, link.password == nil, link.port == nil, link.fragment == nil,
              link.percentEncodedPath == "/api/v1/assets/download",
              let query = link.queryItems, query.count == 1, query[0].name == "token",
              let token = query[0].value, !token.isEmpty, token.utf8.count <= 8192 else {
            throw SoundAPIError.invalidResponse
        }
        return try await media(request("assets/download", query: ["token": token]), video: true)
    }

    private func media(_ request: URLRequest, video: Bool) async throws -> URL {
        let manager = FileManager.default
        let url = manager.temporaryDirectory.appendingPathComponent("LocalioSound-" + UUID().uuidString)
        guard manager.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw SoundAPIError.storage
        }
        defer { try? manager.removeItem(at: url) }
        let file = try FileHandle(forWritingTo: url)
        let (header, response) = try await perform(request, limit: (video ? 100 : 25) * 1_048_576, destination: file)
        try file.close()
        guard header.count >= 32 else { throw SoundAPIError.invalidResponse }
        let fileType: String
        switch (video, response.mimeType) {
        case (true, "video/mp4") where header[4..<8].elementsEqual("ftyp".utf8):
            fileType = "mp4"
        case (false, "audio/wav"), (false, "audio/x-wav"), (false, "audio/wave"):
            guard header.count > 44, header.starts(with: "RIFF".utf8), header[8..<12].elementsEqual("WAVE".utf8) else {
                throw SoundAPIError.invalidResponse
            }
            fileType = "wav"
        case (false, "audio/mpeg") where header.starts(with: "ID3".utf8) || (header[0] == 255 && header[1] & 224 == 224):
            fileType = "mp3"
        case (false, "audio/flac") where header.starts(with: "fLaC".utf8):
            fileType = "flac"
        case (false, "audio/mp4") where header[4..<8].elementsEqual("ftyp".utf8):
            fileType = "m4a"
        case (false, "audio/ogg") where header.starts(with: "OggS".utf8):
            fileType = "ogg"
        default: throw SoundAPIError.invalidResponse
        }
        try Task.checkCancellation()
        let result = url.appendingPathExtension(fileType)
        try manager.moveItem(at: url, to: result)
        return result
    }

    // MARK: - Transport

    private func identifier(_ value: String) throws -> String {
        guard (1...128).contains(value.utf8.count),
              value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            throw SoundAPIError.invalidRequest
        }
        return value
    }

    private func encode(_ dictionary: [String: Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(dictionary) else { throw SoundAPIError.invalidRequest }
        return try JSONSerialization.data(withJSONObject: dictionary)
    }

    private func request(_ path: String, query: [String: String], allowGuest: Bool = false) throws -> URLRequest {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "localiosound.com"
        url.path = "/api/v1/" + path
        let items = query.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !items.isEmpty {
            url.queryItems = items
            // URLSearchParams treats '+' as a space unless explicitly encoded.
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let endpoint = url.url else { throw SoundAPIError.invalidRequest }
        var request = URLRequest(url: endpoint)
        if isAuthenticated {
            try Self.checkKey(apiKey)
            request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
        } else if !allowGuest {
            throw SoundAPIError.keyRequired
        }
        return request
    }

    private func json<Value: Decodable>(_ path: String, method: String = "GET", query: [String: String] = [:],
                                        body: Data? = nil, contentType: String = "application/json",
                                        idempotencyKey: String? = nil, allowGuest: Bool = false) async throws -> Value {
        var request = try request(path, query: query, allowGuest: allowGuest)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let idempotencyKey {
            guard (4...200).contains(idempotencyKey.utf8.count),
                  idempotencyKey.utf8.allSatisfy({ (33...126).contains($0) }) else { throw SoundAPIError.invalidRequest }
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        let (data, _) = try await perform(request, limit: 4 * 1_048_576)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(Value.self, from: data) }
        catch { throw SoundAPIError.invalidResponse }
    }

    /// Keep only a signature in memory for media. Non-success responses are
    /// small JSON errors, never part of a playable file.
    private func perform(_ request: URLRequest, limit: Int,
                         destination: FileHandle? = nil) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        let (stream, continuation) = AsyncThrowingStream<SoundTransfer.Event, Error>.makeStream()
        let transfer = SoundTransfer(limit: limit, continuation: continuation)
        let session = URLSession(configuration: configuration, delegate: transfer, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: request).resume()
        var response: HTTPURLResponse?
        var data = Data()
        for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .response(let http):
                response = http
            case .chunk(let bytes):
                guard let response else { throw SoundAPIError.invalidResponse }
                if let destination, (200...299).contains(response.statusCode) {
                    try destination.write(contentsOf: bytes)
                    data.append(bytes.prefix(48 - data.count))
                } else {
                    data.append(bytes)
                }
            }
        }
        try Task.checkCancellation()
        guard let response else { throw SoundAPIError.invalidResponse }
        guard (200...299).contains(response.statusCode) else {
            throw SoundAPIError.http(response.statusCode, data: data, authenticated: isAuthenticated)
        }
        return (data, response)
    }
}

/// The session serializes delegate callbacks. Count actual bytes even for
/// chunked or compressed responses whose Content-Length is absent or misleading.
private final class SoundTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Event: Sendable { case response(HTTPURLResponse), chunk(Data) }
    private let continuation: AsyncThrowingStream<Event, Error>.Continuation
    private var remaining: Int

    init(limit: Int, continuation: AsyncThrowingStream<Event, Error>.Continuation) {
        remaining = limit
        self.continuation = continuation
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            continuation.finish(throwing: SoundAPIError.invalidResponse)
            completionHandler(.cancel)
            return
        }
        if !(200...299).contains(http.statusCode) { remaining = 65_536 }
        guard response.expectedContentLength <= remaining else {
            continuation.finish(throwing: SoundAPIError.tooLarge)
            completionHandler(.cancel)
            return
        }
        continuation.yield(.response(http))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= remaining else {
            continuation.finish(throwing: SoundAPIError.tooLarge)
            dataTask.cancel()
            return
        }
        remaining -= data.count
        continuation.yield(.chunk(data))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error == nil { continuation.finish() }
        else { continuation.finish(throwing: SoundAPIError.connection) }
    }
}

enum SoundAPIError: Error, LocalizedError, Equatable, Sendable {
    case keychain, keyRequired, invalidKey, plan, scope, credits, invalidRequest, invalidResponse
    case unavailable, preview, rateLimited, connection, videoSize, storage, tooLarge, exportUnavailable
    case lyrics, pending, cannotCancel, limitReached, rejected(Int)

    static func http(_ status: Int, data: Data, authenticated: Bool) -> SoundAPIError {
        // Never display unchecked server messages, credentials, or signed URLs.
        struct Failure: Decodable { let error: String }
        let code = try? JSONDecoder().decode(Failure.self, from: data).error
        switch code {
        case "plan_required": return .plan
        case "missing_scope": return .scope
        case "insufficient_credits": return .credits
        case "invalid_api_key": return .invalidKey
        case "preview_unavailable": return .preview
        case "export_missing", "export_unavailable", "worker_unavailable": return .exportUnavailable
        case "lyrics_unavailable", "english_lyrics_required", "invalid_lyrics": return .lyrics
        case "submission_pending": return .pending
        case "cannot_cancel_completed", "cancel_unconfirmed": return .cannotCancel
        case "monthly_export_limit": return .limitReached
        default: break
        }
        switch status {
        case 401: return authenticated ? .invalidKey : .keyRequired
        case 404, 410: return .unavailable
        case 413: return .tooLarge
        case 422: return .invalidRequest
        case 429: return .rateLimited
        case 300...399: return .invalidResponse
        default: return .rejected(status)
        }
    }

    var errorDescription: String? {
        switch self {
        case .keychain: tr("Klíč LocalioSound není v Klíčence dostupný.")
        case .keyRequired: tr("V nastavení aplikace zadejte klíč API LocalioSound.")
        case .invalidKey: tr("Zkontrolujte klíč API LocalioSound v nastavení aplikace.")
        case .plan: tr("Přístup ke knihovně přes API vyžaduje aktivní tarif LocalioSound.")
        case .scope: tr("Klíči LocalioSound chybí oprávnění ke čtení nebo zápisu hudby.")
        case .credits: tr("K vytvoření skladby není na účtu LocalioSound dost kreditů.")
        case .invalidRequest: tr("Zkontrolujte zadané údaje pro LocalioSound.")
        case .invalidResponse: tr("LocalioSound vrátil neplatnou odpověď.")
        case .unavailable: tr("Tato položka už není v LocalioSound dostupná.")
        case .preview: tr("Ukázka této skladby není dostupná.")
        case .rateLimited: tr("LocalioSound dočasně omezuje požadavky. Zkuste to později.")
        case .connection: tr("Připojení k LocalioSound se nezdařilo. Zkuste to znovu.")
        case .videoSize: tr("Pro export přes LocalioSound zvolte video do 40 MB.")
        case .storage: tr("Stažený soubor nelze uložit.")
        case .tooLarge: tr("Soubor překračuje velikostní limit LocalioSound.")
        case .exportUnavailable: tr("Export přes LocalioSound není dostupný. Zkuste místní export.")
        case .lyrics: tr("Text skladby nelze vytvořit. Zadejte vlastní text v angličtině.")
        case .pending: tr("LocalioSound úlohu právě přijímá. Zkuste to za chvíli.")
        case .cannotCancel: tr("Zrušení se nepodařilo potvrdit. Ověřte stav úlohy.")
        case .limitReached: tr("Vyčerpali jste limit exportů LocalioSound. Zkuste místní export.")
        case .rejected(let status): tr("LocalioSound odmítl požadavek (HTTP %d).", status)
        }
    }
}
