import AVFoundation
import SwiftUI

/// Keep secondary native controls legible on dark surfaces without altering the editor theme.
enum SoundDesign {
    static let tint = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.53, green: 0.71, blue: 1, alpha: 1)
        }
        return NSColor(srgbRed: 0.19, green: 0.34, blue: 0.78, alpha: 1)
    })
}

struct ClipMusicView: View {
    private enum Tab { case library, favorites, own, create, mix }
    let clip: VideoClip
    let settings: ExportSettings
    let onApply: (ClipMusic?, Bool, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var api = LocalioSoundAPI()
    @State private var session = UUID()
    @State private var configured = false
    @State private var tab: Tab
    @State private var draft: ClipMusic?
    @State private var matchVideo = false
    @State private var muteOriginal: Bool
    @State private var account = false
    @State private var request: SoundTrack?
    @State private var failure: String?

    init(clip: VideoClip, settings: ExportSettings, onApply: @escaping (ClipMusic?, Bool, Bool) -> Void) {
        self.clip = clip
        self.settings = settings
        self.onApply = onApply
        _tab = State(initialValue: clip.music == nil ? .library : .mix)
        _draft = State(initialValue: clip.music)
        _muteOriginal = State(initialValue: clip.isOriginalAudioMuted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "waveform").font(.title).foregroundStyle(SoundDesign.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("LocalioSound").font(.title2.bold())
                    Text(clip.fileName + "  ·  " + tr("%.2f s", clip.outputDuration))
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button { account = true } label: {
                    Label(api.isAuthenticated ? tr("Účet") : tr("Připojit účet"), systemImage: "person.crop.circle")
                }.buttonStyle(AppButtonStyle())
            }
            Picker(tr("Hudba"), selection: $tab) {
                Text(tr("Knihovna")).tag(Tab.library)
                Text(tr("Oblíbené")).tag(Tab.favorites)
                Text(tr("Moje skladby")).tag(Tab.own)
                Text(tr("Vytvořit")).tag(Tab.create)
                Text(tr("Mix")).tag(Tab.mix)
            }.pickerStyle(.segmented).labelsHidden()
            Group {
                if configured { panel }
                else { ProgressView() }
            }
            .id(session)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 12) {
                if clip.music != nil {
                    Button(tr("Odebrat hudbu"), role: .destructive) {
                        onApply(nil, false, clip.isOriginalAudioMuted)
                        dismiss()
                    }
                }
                Spacer()
                Button(tr("Zrušit")) { dismiss() }.keyboardShortcut(.cancelAction)
                if tab == .mix, let draft {
                    Button(tr("Použít na klip")) {
                        onApply(draft, matchVideo, muteOriginal)
                        dismiss()
                    }
                    .buttonStyle(AppButtonStyle(primary: true))
                    .disabled(matchVideo && draft.matchingPlaybackRate(for: clip) == nil)
                }
            }
        }
        .padding(24)
        .frame(width: 830, height: 600)
        .tint(SoundDesign.tint)
        .disabled(request != nil)
        .overlay {
            if let request {
                VStack(spacing: 16) {
                    ProgressView(tr("Stahuji skladbu „%@“…", request.title))
                    Button(tr("Zrušit")) { self.request = nil }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
            }
        }
        .onAppear {
            guard !configured else { return }
            do { api = LocalioSoundAPI(apiKey: try LocalioSoundAPI.savedKey()) }
            catch { failure = error.localizedDescription }
            configured = true
        }
        .task(id: request) {
            if let request { await load(request) }
        }
        .sheet(isPresented: $account) {
            VStack {
                ScrollView {
                    LocalioSoundSettings { value in
                        api = value
                        session = UUID()
                    }
                    .padding(4)
                }
                HStack { Spacer(); Button(tr("Hotovo")) { account = false }.keyboardShortcut(.cancelAction) }
            }
            .frame(width: 490, height: 470).padding(24).tint(SoundDesign.tint)
        }
        .alert(tr("Hudba"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    @ViewBuilder private var panel: some View {
        if tab == .mix {
            if let draft {
                SoundMixView(clip: clip, settings: settings, api: api,
                    music: Binding(get: { self.draft ?? draft }, set: { self.draft = $0 }),
                    matchVideo: $matchVideo, muted: $muteOriginal)
            } else {
                VStack(spacing: 12) {
                    Text(tr("Nejdřív vyberte skladbu.")).font(.headline)
                    Button(tr("Vybrat z knihovny")) { tab = .library }
                }
            }
        } else if tab != .library && !api.isAuthenticated {
            VStack(spacing: 14) {
                Text(tr("Pro tuto funkci připojte účet LocalioSound.")).font(.headline)
                Button(tr("Připojit účet")) { account = true }
            }
        } else if tab == .create {
            LocalioSoundGenerationView(api: api, clipDuration: clip.outputDuration) { request = $0 }
        } else {
            SoundCatalogView(api: api, source: tab == .library ? .library : tab == .own ? .own : .favorites,
                             duration: clip.outputDuration, onSelect: { request = $0 }, onConnect: { account = true })
                .id(tab)
        }
    }

    private func load(_ track: SoundTrack) async {
        defer { if !Task.isCancelled { request = nil } }
        do {
            let downloaded = try await api.downloadMusic(track, originalVolume: draft?.originalVolume ?? 1)
            try Task.checkCancellation()
            draft = downloaded
            matchVideo = false
            tab = .mix
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
}
