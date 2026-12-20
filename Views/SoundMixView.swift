import AVFoundation
import SwiftUI

struct SoundMixView: View {
    let clip: VideoClip
    let settings: ExportSettings
    let api: LocalioSoundAPI
    @Binding var music: ClipMusic
    @Binding var matchVideo: Bool
    @Binding var muted: Bool
    @State private var player = AVPlayer()
    @State private var playing = false
    @State private var elapsed = 0.0
    @State private var cloud = false
    @State private var failure: String?

    private var output: VideoClip {
        var result = clip
        result.music = music
        result.isOriginalAudioMuted = muted
        if matchVideo, let rate = music.matchingPlaybackRate(for: clip) { result.playbackRate = rate }
        return result
    }

    private var invalid: Bool { matchVideo && music.matchingPlaybackRate(for: clip) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(music.title).font(.title3.bold()).lineLimit(1).help(music.title)
                Text(tr("%.2f s", music.duration)).foregroundStyle(.secondary)
                Spacer()
                if api.isAuthenticated {
                    Button(tr("Online export MP4…")) {
                        playing = false
                        player.pause()
                        cloud = true
                    }.disabled(invalid)
                }
            }
            HStack(alignment: .top, spacing: 28) {
                preview.frame(width: 318)
                settingsPanel.frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        .sheet(isPresented: $cloud) { SoundCloudExportView(api: api, clip: output, settings: settings, music: music) }
        .onDisappear {
            playing = false
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            PlayerLayerView(player: player)
                .frame(width: 318, height: 179).background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Button {
                    if elapsed >= output.outputDuration - 0.05 { elapsed = 0 }
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 18)
                }.disabled(invalid).accessibilityLabel(playing ? tr("Pozastavit") : tr("Přehrát mix"))
                Slider(value: Binding(get: { min(output.outputDuration, elapsed) }, set: {
                    elapsed = $0
                    player.seek(to: CMTime(seconds: $0, preferredTimescale: 600))
                }), in: 0...output.outputDuration)
                .accessibilityLabel(tr("Pozice v klipu"))
                Text(tr("%.1f s", elapsed)).monospacedDigit()
            }
            Text(tr("Video %.2f s  ·  %.2f×", output.outputDuration, output.effectivePlaybackRate))
                .fontWeight(.medium).monospacedDigit()
            if let failure { Text(failure).foregroundStyle(.red) }
            else if invalid {
                Text(tr("Pro tuto délku hudby by rychlost videa musela být mimo rozsah 0,25× až 4×."))
                    .foregroundStyle(.red)
            } else {
                Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: Playback(clip: output, playing: playing, invalid: invalid)) {
            player.pause()
            player.replaceCurrentItem(with: nil)
            elapsed = min(elapsed, output.outputDuration)
            guard !invalid else { playing = false; return }
            do {
                try await Task.sleep(for: .milliseconds(160))
                let item = try await CompositionBuilder.buildPreviewPlayerItem(clips: [output], settings: settings)
                try Task.checkCancellation()
                failure = nil
                player.replaceCurrentItem(with: item)
                await player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
                try Task.checkCancellation()
                guard playing else { return }
                player.play()
                while true {
                    try await Task.sleep(for: .milliseconds(80))
                    if item.status == .failed { throw item.error ?? CompositionBuilderError.invalidMusic(music.title) }
                    let seconds = player.currentTime().seconds
                    if seconds.isFinite { elapsed = seconds }
                    if elapsed >= output.outputDuration - 0.025 || player.timeControlStatus == .paused {
                        playing = false
                        elapsed = 0
                        return
                    }
                }
            } catch {
                if !Task.isCancelled {
                    failure = error.localizedDescription
                    playing = false
                }
            }
        }
    }

    private struct Playback: Equatable {
        let clip: VideoClip
        let playing: Bool
        let invalid: Bool
    }

    private var explanation: String {
        if matchVideo { return tr("Rychlost videa se nastaví podle zbývající délky skladby. Tempo hudby zůstane stejné.") }
        if music.availableDuration >= output.outputDuration { return tr("Hudba skončí přesně s videem. Delší část skladby se vynechá.") }
        return music.loop ? tr("Kratší skladba se bude opakovat do konce videa.") : tr("Hudba skončí po %.2f s. Video bude pokračovat.", music.availableDuration)
    }

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            Picker(tr("Přizpůsobení délky"), selection: $matchVideo) {
                Text(tr("Hudba podle videa")).tag(false)
                Text(tr("Video podle hudby")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            control(tr("Začátek hudby"), value: $music.startOffset, limit: max(0.001, music.duration - 0.1))
            Toggle(tr("Opakovat kratší hudbu"), isOn: $music.loop)
                .disabled(matchVideo || music.availableDuration >= output.outputDuration)
            HStack(spacing: 18) {
                control(tr("Náběh"), value: $music.fadeIn, limit: 10, stacked: true)
                control(tr("Doznění"), value: $music.fadeOut, limit: 10, stacked: true)
            }
            control(tr("Hudba"), value: $music.volume, percent: true)
            HStack {
                Button(tr("Zeslabit pod řeč (%g dB)", music.duckingDB)) {
                    music.volume = min(music.volume, pow(10, music.duckingDB / 20))
                }
                Spacer()
                Button(tr("Obnovit hlasitosti")) {
                    music.volume = 0.7
                    music.originalVolume = 1
                    muted = false
                }
            }
            control(tr("Původní zvuk"), value: $music.originalVolume, percent: true)
                .disabled(!clip.hasAudio || settings.removeAudio || muted)
            if !clip.hasAudio { Text(tr("Klip nemá zvukovou stopu.")).foregroundStyle(.secondary) }
            else if settings.removeAudio { Text(tr("Původní zvuk je vypnutý pro všechny klipy.")).foregroundStyle(.secondary) }
            else { Toggle(tr("Ztlumit původní zvuk klipu"), isOn: $muted) }
        }
    }

    private func control(_ label: String, value: Binding<Double>, limit: Double = 1,
                         percent: Bool = false, stacked: Bool = false) -> some View {
        let display = percent ? tr("%d %%", Int((value.wrappedValue * 100).rounded())) : tr("%.2f s", value.wrappedValue)
        let slider = Slider(value: value, in: 0...limit).accessibilityLabel(label)
        return VStack(spacing: 3) {
            HStack(spacing: 10) {
                Text(label).frame(minWidth: stacked ? 0 : 104, alignment: .leading)
                if stacked { Spacer() } else { slider }
                Text(display).monospacedDigit().frame(minWidth: 62, alignment: .trailing)
            }
            if stacked { slider }
        }
    }
}
