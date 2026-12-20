import SwiftUI

struct LocalioSoundSettings: View {
    var onChange: (LocalioSoundAPI) -> Void = { _ in }
    @Environment(AppPreferences.self) private var preferences
    @State private var key = ""
    @State private var connected = false
    @State private var saving = false
    @State private var credits: SoundCredits?
    @State private var failure: String?
    @AppStorage(SoundUsageLog.enabledKey) private var report = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("LocalioSound", systemImage: "music.note").font(.title2.bold())
            Text(tr("Katalog můžete procházet bez přihlášení. Pro přehrávání, stažení a tvorbu hudby použijte API klíč účtu s aktivním tarifem a oprávněními music:read a music:write."))
            HStack {
                Link(tr("Spravovat API klíče"), destination: URL(string: preferences.language.resolvedCode == "cs"
                    ? "https://localiosound.com/cs/ucet/" : "https://localiosound.com/account/")!)
                Spacer()
                if connected { Label(tr("Připojeno"), systemImage: "checkmark.circle") }
            }
            if let credits {
                Text(credits.planID + "  ·  " + (credits.unlimited ? tr("Neomezené kredity") : tr("Kredity: %d", credits.balance)))
                    .fontWeight(.medium)
            }
            SecureField(connected ? tr("Nový API klíč") : tr("API klíč"), text: $key)
                .textFieldStyle(.roundedBorder).disabled(saving)
            HStack {
                Button(tr("Uložit připojení")) { saving = true }
                    .disabled(saving || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if saving { ProgressView().controlSize(.small) }
                if connected {
                    Button(tr("Odpojit"), role: .destructive) { disconnect() }.disabled(saving)
                }
            }
            if let failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
            Text(tr("Klíč se uloží do Klíčenky na Macu. Vyhledávání a tvorba hudby odesílají zadané parametry službě LocalioSound. Video se odešle jen při potvrzení online exportu."))
                .foregroundStyle(.secondary)
            Toggle(tr("Zaznamenávat použití skladeb v LocalioSound"), isOn: $report)
                .disabled(!connected)
                .onChange(of: report) { _, value in if !value { SoundUsageLog.shared.reset() } }
            Text(tr("Volitelně odešle ID veřejné skladby, náhodné ID klipu a událost přidání, odebrání nebo exportu. Neodesílá soubor ani jeho název."))
                .foregroundStyle(.secondary)
            if report, let receipt = SoundUsageLog.shared.receipt {
                Text(tr("Poslední potvrzení: %@", receipt)).textSelection(.enabled)
            }
            if report, let error = SoundUsageLog.shared.error {
                Text(error).foregroundStyle(.red)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .tint(SoundDesign.tint)
        .task(id: saving) { if saving { await save() } }
        .task {
            do {
                let api = LocalioSoundAPI(apiKey: try LocalioSoundAPI.savedKey())
                connected = api.isAuthenticated
                if connected {
                    let info = try await api.credits()
                    if !Task.isCancelled, connected, !saving, credits == nil { credits = info }
                }
            } catch { if !Task.isCancelled, !saving, credits == nil { failure = error.localizedDescription } }
        }
    }

    private func save() async {
        failure = nil
        defer { saving = false }
        do {
            let input = key.trimmingCharacters(in: .whitespacesAndNewlines)
            let api = LocalioSoundAPI(apiKey: input)
            let info = try await api.credits()
            // Credits can be visible even when the subscription no longer grants music access.
            _ = try await api.genres()
            try Task.checkCancellation()
            try LocalioSoundAPI.saveKey(input)
            SoundUsageLog.shared.reset()
            report = false
            connected = true
            credits = info
            key = ""
            onChange(api)
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }

    private func disconnect() {
        do {
            try LocalioSoundAPI.saveKey("")
            SoundUsageLog.shared.reset()
            report = false
            credits = nil
            connected = false
            key = ""
            failure = nil
            onChange(LocalioSoundAPI())
        } catch { failure = error.localizedDescription }
    }
}
