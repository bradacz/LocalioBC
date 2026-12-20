import Foundation

enum SoundSource: Hashable, Sendable {
    case library, favorites, own
}

enum SoundUsageEvent: String, Sendable {
    case attached, exported, reverted
}

struct SoundFilter: Hashable, Sendable {
    var query = ""
    var genre = ""
    var vocal = ""
    var platform = ""
    var bpmMin: Int?
    var bpmMax: Int?
    var duration: Int?
    var voiceoverSafe: Bool?
    var mood = ""
    var ownFavoritesOnly = false
}

private struct SoundLabel: Decodable, Hashable, Sendable {
    let en: String
    let cs: String

    var localized: String {
        let language = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system
        return language.resolvedCode == "cs" && !cs.isEmpty ? cs : en
    }
}

struct SoundGenre: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let total: Int

    private enum CodingKeys: String, CodingKey { case id, label, totalTracks }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        name = try fields.decode(SoundLabel.self, forKey: .label).localized
        total = try fields.decodeIfPresent(Int.self, forKey: .totalTracks) ?? 0
    }

    init(id: String, name: String, total: Int = 0) {
        self.id = id
        self.name = name
        self.total = total
    }
}

struct SoundPage: Decodable, Sendable {
    var items: [SoundTrack]
    let nextCursor: Int?
    let total: Int
    let chartIDs: [String]

    private enum CodingKeys: String, CodingKey { case items, nextCursor, total, chartIds }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        items = try fields.decode([SoundTrack].self, forKey: .items)
        nextCursor = try fields.decodeIfPresent(Int.self, forKey: .nextCursor)
        total = try fields.decode(Int.self, forKey: .total)
        chartIDs = try fields.decodeIfPresent([String].self, forKey: .chartIds) ?? []
    }
}

/// Library responses use snake_case, bilingual titles and explicit licensing.
/// Project responses use camelCase, a plain title and a rights status instead.
struct SoundTrack: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let title: String
    let genre: String
    let mood: String
    let vocalMode: String
    let voice: String?
    let modelRevision: String
    let scope: String
    let rightsStatus: String
    var favorite: Bool
    let duration: Double
    let bpm: Int
    let tags: [String]
    let platforms: [String]
    let voiceoverSafe: Bool
    let projectID: String?
    let isShared: Bool
    let freeForSocial: Bool
    let aiMarked: Bool
    let exclusive: Bool
    let indemnity: Bool
    var duckingDB: Double
    var score: Int?
    var reasons: [String] = []
    var isOwn: Bool { projectID != nil }

    private struct Rights: Decodable {
        let scope: String
        let modelRevision: String
        let freeForSocial: Bool
        let aiActArt50Marked: Bool
        let exclusive: Bool
        let indemnity: Bool
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, genre, mood, vocalMode, voice, favorite, durationSec, bpm, tags
        case platformsSupported, voiceoverSafe, recommendedDuckingDb, rights, modelRevision
        case workspaceId, projectId, rightsStatus, visibility, userApproved
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        genre = try fields.decode(String.self, forKey: .genre)
        mood = try fields.decode(String.self, forKey: .mood)
        vocalMode = try fields.decode(String.self, forKey: .vocalMode)
        voice = try fields.decodeIfPresent(String.self, forKey: .voice)
        favorite = try fields.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        duration = try fields.decode(Double.self, forKey: .durationSec)
        bpm = try fields.decode(Int.self, forKey: .bpm)
        tags = try fields.decodeIfPresent([String].self, forKey: .tags) ?? []
        platforms = try fields.decodeIfPresent([String].self, forKey: .platformsSupported) ?? []
        voiceoverSafe = try fields.decode(Bool.self, forKey: .voiceoverSafe)
        duckingDB = try fields.decodeIfPresent(Double.self, forKey: .recommendedDuckingDb) ?? -14
        let rights = try fields.decodeIfPresent(Rights.self, forKey: .rights)
        if let rights {
            title = try fields.decode(SoundLabel.self, forKey: .title).localized
            modelRevision = rights.modelRevision
            rightsStatus = "active"
            projectID = nil
            isShared = true
        } else {
            title = try fields.decode(String.self, forKey: .title)
            modelRevision = try fields.decode(String.self, forKey: .modelRevision)
            rightsStatus = try fields.decode(String.self, forKey: .rightsStatus)
            let workspace = try fields.decode(String.self, forKey: .workspaceId)
            projectID = workspace == "shared_catalog" ? nil : try fields.decode(String.self, forKey: .projectId)
            isShared = try fields.decode(String.self, forKey: .visibility) == "social_library"
        }
        scope = rights?.scope ?? ""
        freeForSocial = rights?.freeForSocial ?? false
        aiMarked = rights?.aiActArt50Marked ?? false
        exclusive = rights?.exclusive ?? false
        indemnity = rights?.indemnity ?? false
    }
}

struct SoundGeneration: Codable, Equatable, Sendable {
    var projectID = "localiobc"
    var title = ""
    var style = "cinematic"
    var mood = "warm"
    var description = ""
    var voice = "instrumental"
    var lyrics = ""
    var hasSpeech = false
    var durationSec = 30
    var bpm = 100
    var instruments: [String] = []

    private enum CodingKeys: String, CodingKey {
        case projectID = "projectId"
        case title, style, mood, description, voice, lyrics, hasSpeech, durationSec, bpm, instruments
    }
}

struct SoundProvider: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let models: [String]
    let creditCost: Int
}

struct SoundCredits: Decodable, Equatable, Sendable {
    let workspaceID: String
    let balance: Int
    let unlimited: Bool
    let planID: String
    let draftCost: Int

    private enum CodingKeys: String, CodingKey { case workspaceId, balance, unlimited, subscription, unitCosts }
    private struct Subscription: Decodable { let planId: String }
    private struct UnitCosts: Decodable { let musicDraftCredits: Int }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        workspaceID = try fields.decode(String.self, forKey: .workspaceId)
        balance = try fields.decode(Int.self, forKey: .balance)
        unlimited = try fields.decode(Bool.self, forKey: .unlimited)
        planID = try fields.decode(Subscription.self, forKey: .subscription).planId
        draftCost = try fields.decode(UnitCosts.self, forKey: .unitCosts).musicDraftCredits
    }
}

struct SoundJob: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let state: String
    let trackID: String?
    let errorCode: String?
    let phase: String?
    let pollAfterMs: Int
    let reservedCredits: Int?

    private enum CodingKeys: String, CodingKey {
        case jobId, state, trackId, errorCode, phase, pollAfterMs, reservedCredits
    }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .jobId)
        state = try fields.decode(String.self, forKey: .state)
        trackID = try fields.decodeIfPresent(String.self, forKey: .trackId)
        errorCode = try fields.decodeIfPresent(String.self, forKey: .errorCode)
        phase = try fields.decodeIfPresent(String.self, forKey: .phase)
        pollAfterMs = try fields.decodeIfPresent(Int.self, forKey: .pollAfterMs) ?? 2_500
        reservedCredits = try fields.decodeIfPresent(Int.self, forKey: .reservedCredits)
    }
}

struct SoundExport: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let state: String
    let signedURL: String?
    let errorCode: String?
    let expiresAt: String?

    private enum CodingKeys: String, CodingKey {
        case id = "exportId", state, signedURL = "signedMp4Url", errorCode, expiresAt = "signedUrlExpiresAt"
    }
}
