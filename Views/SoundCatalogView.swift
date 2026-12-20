import AVFoundation
import SwiftUI

struct SoundCatalogView: View {
    let api: LocalioSoundAPI
    let source: SoundSource
    let duration: Double
    let onSelect: (SoundTrack) -> Void
    let onConnect: () -> Void

    private struct Search: Equatable {
        var filter = SoundFilter()
        var suggest = false
        var speech = false
        var retry = 0
    }

    @State private var search = Search()
    @State private var genres: [SoundGenre] = []
    @State private var tracks: [SoundTrack] = []
    @State private var chart: [String] = []
    @State private var next: Int?
    @State private var more = false
    @State private var fetching = false
    @State private var showFilters = false
    @State private var details: SoundTrack?
    @State private var preview: SoundTrack?
    @State private var playing = false
    @State private var editing = false
    @State private var failure: String?
    @State private var sharing: SoundTrack?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField(tr("Hledat skladbu"), text: $search.filter.query)
                    .textFieldStyle(.roundedBorder)
                    .disabled(source == .own && search.suggest)
                Picker(tr("Žánr"), selection: $search.filter.genre) {
                    Text(tr("Všechny žánry")).tag("")
                    ForEach(genreOptions) { genre in Text(genre.name).tag(genre.id) }
                }.labelsHidden().frame(width: 155)
                Button { showFilters = true } label: {
                    Label(tr("Filtry"), systemImage: "slider.horizontal.3")
                }.popover(isPresented: $showFilters) { filters }
                if source != .favorites {
                    Toggle(tr("Doporučit"), isOn: $search.suggest)
                        .toggleStyle(.button).disabled(!api.isAuthenticated)
                }
                Button { search = Search(retry: search.retry + 1) } label: {
                    Image(systemName: "arrow.counterclockwise")
                }.help(tr("Obnovit a zrušit filtry"))
            }
            if search.suggest {
                HStack {
                    Text(source == .own ? tr("Tipy pro projekt LocalioBC včetně knihovny") : tr("Tipy pro délku %.2f s", duration))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Toggle(tr("Ve videu se mluví"), isOn: $search.speech)
                }
            } else if !api.isAuthenticated {
                Text(tr("Pro přehrávání a přidání skladby připojte účet LocalioSound."))
                    .foregroundStyle(.secondary)
            }
            if let failure {
                HStack {
                    Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(tr("Opakovat")) { search.retry += 1 }
                }
            }
            if fetching && tracks.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tracks.isEmpty {
                Text(tr("Nenašly se žádné skladby.")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(tracks) { track in row(track) }
                        if next != nil {
                            Button(tr("Načíst další")) { more = true }
                                .disabled(fetching).padding(6)
                        }
                    }.padding(4)
                }
                .task(id: more) {
                    guard more, let next else { return }
                    defer { more = false }
                    await fetch(search, cursor: next)
                }
            }
        }
        .task {
            if api.isAuthenticated { genres = (try? await api.genres()) ?? [] }
        }
        .task(id: search) {
            tracks = []
            next = nil
            preview = nil
            failure = nil
            more = false
            await fetch(search)
        }
        .task(id: preview?.id) {
            playing = false
            if let preview { await listen(preview) }
        }
        .sheet(item: $details) { track in
            SoundTrackDetails(api: api, track: track)
        }
        .alert(tr("Změnit sdílení skladby?"), isPresented: Binding(
            get: { sharing != nil }, set: { if !$0 { sharing = nil } }
        ), presenting: sharing) { track in
            Button(tr("Zrušit"), role: .cancel) {}
            Button(track.isShared ? tr("Skrýt") : tr("Zveřejnit")) { change(track, share: true) }
        } message: { track in
            Text(track.isShared ? tr("Skladba zmizí z veřejné knihovny.") :
                 tr("Skladba bude k dispozici ostatním uživatelům LocalioSound."))
        }
    }

    private var genreOptions: [SoundGenre] {
        if !genres.isEmpty { return genres }
        return ["radio", "jazz", "rock", "pop", "melancholy", "cinematic", "electronic", "acoustic", "sport", "ambient", "lofi"]
            .map { SoundGenre(id: $0, name: $0.capitalized) }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Filtry")).font(.headline)
            if search.suggest {
                TextField(tr("Nálada"), text: $search.filter.mood)
            } else {
                Picker(tr("Délka"), selection: $search.filter.duration) {
                    Text(tr("Libovolná")).tag(nil as Int?)
                    ForEach([15, 30], id: \.self) { Text("\($0) s").tag(Optional($0)) }
                }
                Toggle(tr("Vhodné pod mluvené slovo"), isOn: Binding(
                    get: { search.filter.voiceoverSafe == true },
                    set: { search.filter.voiceoverSafe = $0 ? true : nil }))
                if source == .own { Toggle(tr("Jen oblíbené"), isOn: $search.filter.ownFavoritesOnly) }
            }
            if source != .own || !search.suggest {
                Picker(tr("Zpěv"), selection: $search.filter.vocal) {
                    Text(tr("Vše")).tag("")
                    Text(tr("Instrumentální")).tag("instrumental")
                    Text(tr("Se zpěvem")).tag("vocals")
                }
                HStack {
                    Text("BPM")
                    TextField(tr("Od"), value: $search.filter.bpmMin, format: .number)
                    TextField(tr("Do"), value: $search.filter.bpmMax, format: .number)
                }
            }
            if source != .own {
                Picker(tr("Platforma"), selection: $search.filter.platform) {
                    Text(tr("Vše")).tag("")
                    Text("Instagram Reels").tag("instagram_reels")
                    Text("YouTube Shorts").tag("youtube_shorts")
                    Text("TikTok").tag("tiktok")
                    Text("LinkedIn").tag("linkedin")
                }
            }
            HStack {
                Button(tr("Zrušit filtry")) { search.filter = SoundFilter() }
                Spacer()
                Button(tr("Hotovo")) { showFilters = false }
            }
        }.frame(width: 270).padding(20)
    }

    private func row(_ track: SoundTrack) -> some View {
        let active = preview?.id == track.id
        return HStack(spacing: 14) {
            Button {
                if api.isAuthenticated { preview = active ? nil : track }
                else { onConnect() }
            } label: {
                Group {
                    if active && !playing { ProgressView().controlSize(.small) }
                    else { Image(systemName: active ? "stop.circle.fill" : "play.circle").font(.title) }
                }.frame(width: 30, height: 32).foregroundStyle(SoundDesign.tint)
            }.buttonStyle(.plain).accessibilityLabel(active ? tr("Zastavit") : tr("Přehrát ukázku"))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let rank = chart.firstIndex(of: track.id) {
                        Text("#\(rank + 1)").foregroundStyle(SoundDesign.tint)
                    }
                    Text(track.title).fontWeight(.semibold).lineLimit(1).help(track.title)
                }
                Text([track.genre.capitalized, track.mood.capitalized,
                      track.vocalMode == "instrumental" ? tr("Instrumentální") : tr("Se zpěvem")]
                    .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("\(track.bpm) BPM").foregroundStyle(.secondary)
            Text(tr("%.1f s", track.duration)).monospacedDigit()
            Button { details = track } label: { Image(systemName: "info.circle") }
                .buttonStyle(.plain).accessibilityLabel(tr("Podrobnosti a práva"))
            if track.isOwn {
                Button { sharing = track } label: {
                    Image(systemName: track.isShared ? "globe" : "lock")
                }.buttonStyle(.plain).help(tr("Změnit sdílení")).disabled(editing)
            }
            Button {
                if api.isAuthenticated { change(track, share: false) } else { onConnect() }
            } label: {
                Image(systemName: track.favorite ? "heart.fill" : "heart")
                    .foregroundStyle(track.favorite ? SoundDesign.tint : Color.secondary)
            }.buttonStyle(.plain).disabled(editing).accessibilityLabel(tr("Oblíbené"))
            Button(tr("Vybrat")) {
                preview = nil
                if api.isAuthenticated { onSelect(track) } else { onConnect() }
            }.disabled(track.rightsStatus != "active" || editing)
        }
    }

    private func fetch(_ input: Search, cursor: Int = 0) async {
        fetching = true
        defer { if !Task.isCancelled, input == search { fetching = false } }
        do {
            if cursor == 0 { try await Task.sleep(for: .milliseconds(260)) }
            if input.suggest {
                let items = source == .own
                    ? try await api.projectRecommendations(input.filter, projectID: "localiobc", duration: duration, hasSpeech: input.speech)
                    : try await api.recommendations(input.filter, duration: duration, hasSpeech: input.speech)
                try Task.checkCancellation()
                guard input == search else { return }
                chart = []
                tracks = items
            } else {
                let page = try await api.tracks(input.filter, source: source, cursor: cursor)
                try Task.checkCancellation()
                guard input == search else { return }
                chart = page.chartIDs
                var seen = Set(tracks.map(\.id))
                tracks.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
                next = page.nextCursor.flatMap { $0 > cursor ? $0 : nil }
            }
        } catch { if !Task.isCancelled, input == search { failure = error.localizedDescription } }
    }

    private func listen(_ track: SoundTrack) async {
        defer { if !Task.isCancelled { preview = nil } }
        do {
            let file = SoundTemporaryFile(try await api.audio(track, preview: true))
            defer { withExtendedLifetime(file) {} }
            try Task.checkCancellation()
            let audio = try AVAudioPlayer(contentsOf: file.fileURL)
            guard audio.play() else { throw CompositionBuilderError.invalidMusic(track.title) }
            defer { audio.stop() }
            playing = true
            while audio.isPlaying { try await Task.sleep(for: .milliseconds(125)) }
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }

    private func change(_ track: SoundTrack, share: Bool) {
        editing = true
        failure = nil
        Task {
            defer { editing = false }
            do {
                var changed = track
                if share {
                    changed = try await api.setShared(track, shared: !track.isShared)
                } else {
                    try await api.setFavorite(track, favorite: !track.favorite)
                    changed.favorite.toggle()
                }
                if let index = tracks.firstIndex(where: { $0.id == track.id }) {
                    if !changed.favorite && (source == .favorites || search.filter.ownFavoritesOnly) {
                        tracks.remove(at: index)
                    } else { tracks[index] = changed }
                }
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct SoundTrackDetails: View {
    let api: LocalioSoundAPI
    let track: SoundTrack
    @State private var full: SoundTrack?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let item = full ?? track
        VStack(alignment: .leading, spacing: 14) {
            Text(item.title).font(.title2.bold())
            Text([item.genre, item.mood, item.voice, item.vocalMode].compactMap { $0 }.joined(separator: " · "))
            if !item.tags.isEmpty { Text(item.tags.joined(separator: ", ")).foregroundStyle(.secondary) }
            if let score = track.score {
                Text(tr("Doporučení: %d", score) + "  ·  " + track.reasons.joined(separator: ", "))
            }
            Text(tr("Doporučené zeslabení hudby: %g dB", track.duckingDB))
            Text(tr("Podrobnosti a práva")).font(.headline)
            Text([item.scope, item.rightsStatus, item.modelRevision].filter { !$0.isEmpty }.joined(separator: " · "))
            if !item.scope.isEmpty {
                Text([item.freeForSocial ? tr("Pro sociální sítě zdarma") : nil, item.aiMarked ? tr("Označeno jako AI") : nil,
                      item.exclusive ? tr("Exkluzivní") : tr("Nevýhradní"), item.indemnity ? tr("S odškodněním") : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                Text(item.platforms.joined(separator: ", "))
            }
            HStack { Spacer(); Button(tr("Hotovo")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(26).frame(width: 490).textSelection(.enabled).tint(SoundDesign.tint)
        .task {
            if api.isAuthenticated {
                full = track.isOwn ? try? await api.ownTrack(track.id) : try? await api.track(track.id)
            }
        }
    }
}
