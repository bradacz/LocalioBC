import AVFoundation
import CryptoKit
import SwiftUI

/// A request may be accepted while the user is in another tab. Keep the in-flight
/// submission per workspace, and persist only the job ID and opaque retry keys.
@MainActor @Observable
private final class SoundGenerationRun {
    private static var sessions: [String: SoundGenerationRun] = [:]
    private let storageKey: String
    private(set) var jobID: String?
    private(set) var submitting = false
    var error: String?

    static func session(for workspace: String) -> SoundGenerationRun {
        if let run = sessions[workspace] { return run }
        let run = SoundGenerationRun(workspace: workspace)
        sessions[workspace] = run
        return run
    }

    private init(workspace: String) {
        storageKey = "localioSound.generation." + workspace
        jobID = UserDefaults.standard.string(forKey: storageKey)
    }

    func submit(_ input: SoundGeneration, api: LocalioSoundAPI) async {
        guard !submitting, jobID == nil else { return }
        submitting = true
        error = nil
        defer { submitting = false }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let digest = SHA256.hash(data: try encoder.encode(input))
            let retryKey = storageKey + ".retry." + Data(digest).base64EncodedString()
            let defaults = UserDefaults.standard
            let requestID = defaults.string(forKey: retryKey) ?? UUID().uuidString
            defaults.set(requestID, forKey: retryKey)
            let accepted = try await api.generate(input, idempotencyKey: requestID)
            defaults.set(accepted.id, forKey: storageKey)
            defaults.removeObject(forKey: retryKey)
            jobID = accepted.id
        } catch {
            self.error = error.localizedDescription
        }
    }

    func finish() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        jobID = nil
        error = nil
    }
}

struct LocalioSoundGenerationView: View {
    let api: LocalioSoundAPI
    let onSelect: (SoundTrack) -> Void

    @State private var draft: SoundGeneration
    @State private var instruments = ""
    @State private var provider: SoundProvider?
    @State private var credits: SoundCredits?
    @State private var run: SoundGenerationRun?
    @State private var result: SoundTrack?
    @State private var phase = ""
    @State private var retry = 0
    @State private var busy = false
    @State private var failure: String?
    @State private var confirmSharing = false
    @State private var confirmLyrics = false
    @State private var confirmGeneration = false
    @State private var playing = false
    @State private var loadingPreview = false

    init(api: LocalioSoundAPI, clipDuration: Double, onSelect: @escaping (SoundTrack) -> Void) {
        self.api = api
        self.onSelect = onSelect
        var input = SoundGeneration()
        input.durationSec = clipDuration > 15 ? 30 : 15
        _draft = State(initialValue: input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let provider {
                    Label(provider.name, systemImage: "waveform")
                        .help(provider.models.joined(separator: ", "))
                }
                Spacer()
                if let credits {
                    Text(credits.unlimited ? tr("Neomezené kredity") : tr("Kredity na účtu: %d", credits.balance))
                        .monospacedDigit()
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if let run, let credits {
                if let result {
                    finishedTrack(result)
                } else if run.submitting || run.jobID != nil {
                    progress(run)
                } else {
                    composer(run, credits: credits)
                }
            } else {
                VStack {
                    if failure == nil {
                        ProgressView(tr("Načítám hudební model a kredity…"))
                    } else {
                        Button(tr("Zkusit znovu")) { Task { await loadAccount() } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = failure ?? run?.error {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.orange)
            }
        }
        .task { await loadAccount() }
        .task(id: "\(retry)/\(run?.jobID ?? "")") {
            if let run, let id = run.jobID { await monitor(id, run: run) }
        }
        .task(id: playing) {
            if playing, let result {
                await playPreview(result)
            } else {
                loadingPreview = false
            }
        }
        .onDisappear { playing = false }
    }

    private func composer(_ run: SoundGenerationRun, credits: SoundCredits) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        field(tr("Název skladby")) {
                            TextField(tr("Volitelné"), text: $draft.title)
                        }
                        HStack(spacing: 12) {
                            choice(tr("Žánr"), value: $draft.style, options: Self.styles)
                            choice(tr("Nálada"), value: $draft.mood, options: Self.moods)
                        }
                        HStack(spacing: 16) {
                            field(tr("Délka skladby")) {
                                Picker(tr("Délka skladby"), selection: $draft.durationSec) {
                                    Text("15 s").tag(15)
                                    Text("30 s").tag(30)
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                            }
                            field(tr("Tempo")) {
                                HStack(spacing: 8) {
                                    Slider(value: Binding(get: { Double(draft.bpm) },
                                                          set: { draft.bpm = Int($0.rounded()) }),
                                           in: 60...160, step: 1)
                                        .accessibilityValue("\(draft.bpm) BPM")
                                    Text("\(draft.bpm) BPM").monospacedDigit().fixedSize()
                                }
                            }
                        }
                        field(tr("Nástroje v angličtině, oddělené čárkou")) {
                            TextField("piano, strings, acoustic guitar", text: $instruments)
                        }
                        Toggle(tr("Nechat prostor pro mluvený komentář"), isOn: $draft.hasSpeech)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        field(tr("Jak má skladba znít?")) {
                            TextField(tr("Popište styl, atmosféru nebo příběh"), text: $draft.description, axis: .vertical)
                                .lineLimit(3...4)
                        }
                        choice(tr("Zpěv"), value: $draft.voice, options: Self.voices)
                        if draft.voice != "instrumental" {
                            lyricsEditor
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .textFieldStyle(.roundedBorder)
                .disabled(busy)
                .padding(3)
            }
            HStack(spacing: 16) {
                let issue = validationMessage(credits)
                Text(issue ?? tr("LocalioSound obdrží zadání a uloží skladbu jako soukromou."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(credits.draftCost == 1 ? tr("Vytvořit skladbu · 1 kredit") : tr("Vytvořit skladbu · %d kreditů", credits.draftCost)) {
                    confirmGeneration = true
                }
                .buttonStyle(AppButtonStyle(primary: true))
                .disabled(busy || issue != nil)
                .accessibilityIdentifier("localioSoundGenerate")
                .alert(tr("Odeslat zadání k vytvoření hudby?"), isPresented: $confirmGeneration) {
                    Button(tr("Zrušit"), role: .cancel) {}
                    Button(tr("Souhlasím a chci vytvořit skladbu")) {
                        var input = draft
                        input.instruments = instrumentNames
                        if input.voice == "instrumental" { input.lyrics = "" }
                        failure = nil
                        Task { await run.submit(input, api: api) }
                    }
                } message: {
                    Text(tr("LocalioSound předá službě RunPod upravené zadání, ID úlohy, hudební nastavení a případný text písně. Video se neodesílá. Cena v kreditech: %d.", credits.draftCost))
                }
            }
        }
    }

    private var lyricsEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Anglický text")).font(.subheadline.weight(.medium))
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(tr("Navrhnout text zdarma")) {
                    confirmLyrics = true
                }
                .disabled(draft.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          draft.description.utf16.count > 400)
                .alert(draft.lyrics.isEmpty ? tr("Navrhnout text zdarma") : tr("Nahradit text novým návrhem?"), isPresented: $confirmLyrics) {
                    Button(tr("Souhlasím a chci návrh textu"), action: writeLyrics)
                    Button(tr("Zrušit"), role: .cancel) {}
                } message: {
                    Text(tr("LocalioSound odešle popis skladby a hudební nastavení službě Cloudflare AI, která navrhne anglický text. Video se neodesílá."))
                }
            }
            TextField(tr("Napište vlastní text nebo popište skladbu a nechte si text navrhnout."),
                      text: $draft.lyrics, axis: .vertical)
                .lineLimit(3...6)
            Text(tr("Slova: %d z %d", wordCount, wordLimit))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func progress(_ run: SoundGenerationRun) -> some View {
        VStack(spacing: 14) {
            if failure == nil { ProgressView() }
            Text(run.submitting ? tr("Odesílám zadání…") : phase)
            if let id = run.jobID {
                HStack {
                    if failure != nil {
                        Button(tr("Ověřit stav")) { retry += 1 }
                    }
                    Button(tr("Zrušit generování")) { cancelJob(id, run: run) }
                }
                .disabled(busy)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func finishedTrack(_ track: SoundTrack) -> some View {
        VStack(spacing: 14) {
            Text(track.title).font(.title2.weight(.semibold))
            Text("\(track.bpm) BPM · " + tr("%.1f s", track.duration) + " · " +
                 (track.isShared ? tr("Sdílená knihovna") : tr("Soukromá skladba")))
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Button {
                    playing.toggle()
                } label: {
                    Label(playing ? tr("Zastavit ukázku") : tr("Přehrát ukázku"),
                          systemImage: playing ? "stop.fill" : "play.fill")
                }
                if loadingPreview { ProgressView().controlSize(.small) }
                Button {
                    updateResult(track, share: false)
                } label: {
                    Image(systemName: track.favorite ? "heart.fill" : "heart")
                }
                .accessibilityLabel(track.favorite ? tr("Odebrat z oblíbených") : tr("Přidat k oblíbeným"))
                Button(track.isShared ? tr("Ukončit sdílení") : tr("Sdílet v knihovně")) { confirmSharing = true }
                    .confirmationDialog(tr("Změnit viditelnost skladby?"), isPresented: $confirmSharing, titleVisibility: .visible) {
                        Button(track.isShared ? tr("Ukončit sdílení") : tr("Sdílet v knihovně")) {
                            updateResult(track, share: true)
                        }
                        Button(tr("Zrušit"), role: .cancel) {}
                    } message: {
                        Text(track.isShared ? tr("Skladba zůstane ve vaší soukromé sbírce.") :
                             tr("Ostatní uživatelé LocalioSound budou moci skladbu včetně zpěvu poslouchat a používat."))
                    }
            }
            HStack(spacing: 12) {
                Button(tr("Další varianta")) {
                    playing = false
                    result = nil
                    failure = nil
                }
                Button(tr("Použít v klipu")) {
                    playing = false
                    onSelect(track)
                }
                .buttonStyle(AppButtonStyle(primary: true))
                .disabled(track.rightsStatus != "active")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(busy)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.medium))
            content().accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choice(_ label: String, value: Binding<String>, options: [(String, String)]) -> some View {
        field(label) {
            Picker(label, selection: value) {
                ForEach(options, id: \.0) { option in Text(tr(option.1)).tag(option.0) }
            }
            .labelsHidden()
        }
    }

    private var instrumentNames: [String] {
        instruments.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private var wordLimit: Int { draft.durationSec == 15 ? 50 : 100 }

    private var wordCount: Int {
        draft.lyrics.split(whereSeparator: \.isNewline).reduce(0) { count, line in
            let value = line.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("[") && value.hasSuffix("]") { return count }
            return count + value.matches(of: /[a-zA-Z]+(?:['‘’][a-zA-Z]+)?/).count
        }
    }

    private func validationMessage(_ credits: SoundCredits) -> String? {
        if !credits.unlimited && credits.balance < credits.draftCost {
            return tr("Na vytvoření skladby nemáte dostatek kreditů.")
        }
        if draft.title.utf16.count > 120 || draft.description.utf16.count > 400 {
            return tr("Název může mít až 120 znaků a popis až 400.")
        }
        if instrumentNames.count > 12 || instrumentNames.contains(where: {
            $0.utf16.count > 48 || $0.localizedCaseInsensitiveContains("www.") ||
                $0.range(of: "^[a-zA-Z0-9][a-zA-Z0-9 &'#().+/-]*$", options: .regularExpression) == nil
        }) {
            return tr("Zadejte nejvýše 12 anglických názvů nástrojů, každý do 48 znaků.")
        }
        if draft.voice != "instrumental" {
            if wordCount == 0 { return tr("Pro zpěv přidejte anglický text.") }
            if wordCount > wordLimit || draft.lyrics.utf16.count > 1200 {
                return tr("Zkraťte text na %d slov a nejvýše 1 200 znaků.", wordLimit)
            }
        }
        return nil
    }

    private func loadAccount() async {
        failure = nil
        do {
            async let models = api.providers()
            let account = try await api.credits()
            let supported = try await models
            try Task.checkCancellation()
            provider = supported.first
            credits = account
            run = SoundGenerationRun.session(for: account.workspaceID)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func writeLyrics() {
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do { draft.lyrics = try await api.lyrics(draft) }
            catch { failure = error.localizedDescription }
        }
    }

    private func monitor(_ id: String, run: SoundGenerationRun) async {
        failure = nil
        phase = tr("Ověřuji stav skladby…")
        do {
            while run.jobID == id {
                let job = try await api.job(id)
                try Task.checkCancellation()
                guard run.jobID == id else { return }
                switch job.state {
                case "ready":
                    guard let trackID = job.trackID else { throw SoundAPIError.invalidResponse }
                    let track = try await api.ownTrack(trackID)
                    try Task.checkCancellation()
                    guard run.jobID == id else { return }
                    result = track
                case "failed", "cancelled":
                    failure = job.state == "failed" ? tr("Skladbu se nepodařilo vytvořit. Zkontrolujte zůstatek kreditů.") : tr("Generování zrušeno.")
                default:
                    switch job.state {
                    case "queued": phase = tr("Skladba čeká ve frontě…")
                    case "validating": phase = tr("LocalioSound ověřuje nahrávku…")
                    default: phase = tr("LocalioSound vytváří skladbu…")
                    }
                    try await Task.sleep(for: .milliseconds(max(1_000, min(30_000, job.pollAfterMs))))
                    continue
                }
                run.finish()
                Task { await refreshBalance() }
                return
            }
        } catch {
            guard !Task.isCancelled, run.jobID == id else { return }
            if error as? SoundAPIError == .unavailable { run.finish() }
            failure = error.localizedDescription
        }
    }

    private func cancelJob(_ id: String, run: SoundGenerationRun) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let cancelled = try await api.cancel(id)
                guard run.jobID == id, cancelled.state == "cancelled" else { return }
                run.finish()
                failure = tr("Generování zrušeno.")
                await refreshBalance()
            } catch {
                if run.jobID == id { failure = error.localizedDescription }
            }
        }
    }

    private func refreshBalance() async {
        if let account = try? await api.credits() { credits = account }
    }

    private func updateResult(_ track: SoundTrack, share: Bool) {
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                if share {
                    result = try await api.setShared(track, shared: !track.isShared)
                } else {
                    try await api.setFavorite(track, favorite: !track.favorite)
                    result?.favorite = !track.favorite
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func playPreview(_ track: SoundTrack) async {
        failure = nil
        loadingPreview = true
        defer {
            if !Task.isCancelled {
                playing = false
                loadingPreview = false
            }
        }
        do {
            let url = try await api.audio(track, preview: true)
            defer { try? FileManager.default.removeItem(at: url) }
            try Task.checkCancellation()
            let player = try AVAudioPlayer(contentsOf: url)
            loadingPreview = false
            guard player.play() else { throw URLError(.cannotDecodeContentData) }
            defer { player.stop() }
            while player.isPlaying { try await Task.sleep(for: .milliseconds(100)) }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private static let styles = [
        ("cinematic", "Filmová"), ("electronic", "Elektronická"), ("acoustic", "Akustická"),
        ("radio", "Staré rádio"), ("sport", "Sport"), ("silent-film", "Němý film"),
        ("melancholy", "Balada"), ("jazz", "Jazz"), ("rock", "Rock"), ("pop", "Pop"),
        ("ambient", "Ambient"), ("lofi", "Lo-fi")
    ]
    private static let moods = [
        ("warm", "Hřejivá"), ("upbeat", "Veselá"), ("calm", "Klidná"), ("energetic", "Energická"),
        ("melancholic", "Melancholická"), ("suspense", "Napínavá"), ("dreamy", "Zasněná"),
        ("epic", "Epická"), ("romantic", "Romantická")
    ]
    private static let voices = [
        ("instrumental", "Bez zpěvu"), ("female", "Zpěvačka"), ("male", "Zpěvák"),
        ("duet", "Duet"), ("choir", "Sbor")
    ]
}
