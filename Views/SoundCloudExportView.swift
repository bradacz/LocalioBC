import SwiftUI
import UniformTypeIdentifiers

/// Optional LocalioSound rendering. The ordinary editor export never uploads video.
struct SoundCloudExportView: View {
    let api: LocalioSoundAPI
    let clip: VideoClip
    let settings: ExportSettings
    let music: ClipMusic

    @Environment(\.dismiss) private var dismiss
    @State private var speech = false
    @State private var attenuation = -14.0
    @State private var consent = false
    @State private var submitting = false
    @State private var requestID = UUID().uuidString
    @State private var sourceID: String?
    @State private var jobID: String?
    @State private var progress = ""
    @State private var failure: String?
    @State private var result: SoundTemporaryFile?

    private var valid: Bool { (10...30).contains(clip.outputDuration) && (0...30).contains(music.startOffset) }
    private var silent: Bool { settings.removeAudio || clip.originalAudioVolume == 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(tr("Online export MP4"), systemImage: "icloud.and.arrow.up").font(.title2.bold())
            Text(tr("LocalioSound zpracuje upravený klip (%.2f s) s vybranou skladbou. Zdroj lze použít 24 hodin a výsledek stáhnout po dobu 30 dní.", clip.outputDuration))
            Text(tr("Server použije začátek hudby a vlastní mix s normalizací na −16 LUFS. Ztlumení původního zvuku zůstane. Pro přesné hlasitosti, smyčku a náběhy použijte běžný export na Macu."))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                Toggle(tr("Ve videu se mluví"), isOn: $speech).disabled(silent)
                HStack {
                    Text(tr("Zeslabení hudby"))
                    Slider(value: $attenuation, in: -60...0, step: 1)
                    Text(tr("%g dB", attenuation)).monospacedDigit()
                }
                if !valid {
                    Text(tr("Online export vyžaduje video o délce 10 až 30 s, posun hudby nejvýše 30 s a soubor do 40 MiB."))
                        .foregroundStyle(.red)
                }
                Toggle(tr("Souhlasím s odesláním videa do LocalioSound a případným čerpáním tarifu."), isOn: $consent)
                if music.isOwn {
                    Text(tr("První úspěšný online export může zpřístupnit vytvořenou skladbu ostatním uživatelům v knihovně LocalioSound."))
                        .fontWeight(.medium)
                }
            }.disabled(submitting || sourceID != nil)
            if let failure { Text(failure).foregroundStyle(.red) }
            if submitting {
                HStack { ProgressView().controlSize(.small); Text(progress) }
                Text(tr("Zavřením okna zastavíte sledování. Přijatou úlohu může služba dokončit."))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(tr("Zavřít")) { dismiss() }.keyboardShortcut(.cancelAction)
                if let result {
                    Button(tr("Uložit MP4…")) { save(result.fileURL) }.buttonStyle(AppButtonStyle(primary: true))
                } else {
                    Button(sourceID == nil ? tr("Odeslat a exportovat") : tr("Pokračovat")) {
                        failure = nil
                        submitting = true
                    }.buttonStyle(AppButtonStyle(primary: true)).disabled(!consent || submitting || !valid)
                }
            }
        }
        .padding(26).frame(width: 550).tint(SoundDesign.tint)
        .onAppear { attenuation = min(0, max(-60, music.duckingDB.rounded())) }
        .task(id: submitting) {
            if submitting { await render() }
        }
    }

    private func render() async {
        defer { submitting = false }
        let project = music.projectID ?? "localiobc"
        do {
            if sourceID == nil {
                progress = tr("Připravuji video…")
                var input = clip
                // Bake in the source gain, without mixing in the downloaded music a second time.
                input.music?.volume = 0
                var configuration = ExportSettings()
                configuration.resolutionLimit = settings.resolutionLimit
                configuration.removeAudio = silent
                configuration.compressionMode = .targetSize
                configuration.targetSizeMB = 36
                let temp = SoundTemporaryFile(FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4"))
                defer { withExtendedLifetime(temp) {} }
                _ = try await VideoExporter.export(clips: [input], settings: configuration, to: temp.fileURL) { _ in }
                try Task.checkCancellation()
                progress = tr("Odesílám video…")
                let data = try Data(contentsOf: temp.fileURL, options: .mappedIfSafe)
                sourceID = try await api.uploadVideo(data, projectID: project)
            }
            try Task.checkCancellation()
            if let sourceID, jobID == nil {
                progress = tr("Zadávám online export…")
                let job = try await api.createExport(projectID: project, trackID: music.trackID, sourceVideoID: sourceID,
                    draftID: clip.id.uuidString, revision: requestID, duckingDB: attenuation, offset: music.startOffset,
                    hasSpeech: speech, idempotencyKey: requestID)
                jobID = job.id
            }
            guard let jobID else { throw SoundAPIError.invalidResponse }
            progress = tr("Čekám na dokončení exportu…")
            for _ in 0..<180 {
                try Task.checkCancellation()
                let status = try await api.exportStatus(jobID)
                if status.state == "ready", let url = status.signedURL {
                    progress = tr("Stahuji MP4…")
                    result = SoundTemporaryFile(try await api.downloadVideo(url))
                    return
                }
                if status.state == "failed" {
                    self.jobID = nil
                    requestID = UUID().uuidString
                    failure = tr("Online export selhal. Zkuste to znovu.")
                    return
                }
                try await Task.sleep(for: .seconds(3))
            }
            failure = tr("Export ještě není hotový. Pokračujte ve sledování úlohy.")
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }

    private func save(_ url: URL) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = clip.url.deletingPathExtension().lastPathComponent + "-LocalioSound.mp4"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        let access = SecurityScopedAccess(target)
        defer { withExtendedLifetime(access) {} }
        do {
            try Data(contentsOf: url, options: .mappedIfSafe).write(to: target, options: .atomic)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}
