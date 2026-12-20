import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: AppPreferences
    #if !APP_STORE
    @EnvironmentObject private var updates: AppUpdateController
    #endif
    var initialTab = 0
    // Sheet presentations must finish dismissing before Sparkle can terminate.
    // The standalone Settings scene can execute these actions directly.
    var performUpdateAction: (@MainActor (@escaping @MainActor () -> Void) -> Void)?
    @State private var selectedTab = 0
    @State private var showPrivacy = false
    @State private var showLicense = false
    @Environment(\.dismiss) private var dismiss

    private let accent = AppDesign.accent
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }

    var body: some View {
        let _ = preferences.language
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        if selectedTab == 0 { generalContent }
                        else if selectedTab == 1 { aboutContent }
                        else if selectedTab == 2 { BunnyStorageView() }
                        else { LocalioSoundSettings() }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(preferences.language)
                Divider()
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                    Text(selectedTab >= 2 ? tr("Připojení potvrďte tlačítkem Uložit připojení.") : tr("Změny se ukládají automaticky."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("Zavřít")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.regular)
                }
                .font(.caption)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
            }
        }
        .frame(width: 760, height: 610)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .onAppear { selectedTab = initialTab }
        .sheet(isPresented: $showPrivacy) { PrivacyPolicyView() }
        .sheet(isPresented: $showLicense) { LicenseView() }
        .preferredColorScheme(preferences.appearance.colorScheme)
        .environment(\.locale, Locale(identifier: preferences.language.resolvedCode))
        .environment(preferences)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 38, height: 38)
                Text("LocalioBC").font(.system(size: 15, weight: .semibold))
            }
            .padding(.bottom, 28)
            navigationItem(tr("Obecné"), icon: "slider.horizontal.3", tab: 0)
            navigationItem(tr("O aplikaci"), icon: "info.circle", tab: 1)
            navigationItem("Bunny Storage", icon: "externaldrive.badge.icloud", tab: 2)
            navigationItem("LocalioSound", icon: "music.note", tab: 3)
            Spacer()
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Verze %@", version))
                Text("LocalioBuzz").fontWeight(.medium)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, 10)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(width: 184)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.025))
    }

    private func navigationItem(_ title: String, icon: String, tab: Int) -> some View {
        Button { selectedTab = tab } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .regular))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .foregroundStyle(selectedTab == tab ? Color.white : Color.primary)
                .background(selectedTab == tab ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
        .accessibilityIdentifier("settingsTab-\(tab)")
    }

    private var generalContent: some View {
        Group {
            heading(tr("Nastavení"), subtitle: tr("Přizpůsobte si své pracovní prostředí."))
            VStack(alignment: .leading, spacing: 14) {
                sectionHeading(tr("Vzhled"), subtitle: tr("Vyberte vzhled aplikace nebo jej slaďte se systémem."))
                HStack(spacing: 12) {
                    ForEach(AppAppearance.allCases) { appearance in
                        AppearanceOption(appearance: appearance, selected: preferences.appearance == appearance, accent: accent) {
                            preferences.appearance = appearance
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                sectionHeading(tr("Jazyk"), subtitle: tr("Jazyk rozhraní můžete kdykoli změnit."))
                HStack(spacing: 12) {
                    Image(systemName: "globe")
                        .font(.system(size: 19))
                        .foregroundStyle(.secondary)
                        .frame(width: 30)
                    Text(tr("Jazyk aplikace")).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    Picker(tr("Jazyk"), selection: $preferences.language) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
            }
            Label(tr("Změny se projeví ihned. Aplikaci není potřeba restartovat."), systemImage: "bolt")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            #if !APP_STORE
            updateContent
            #endif
        }
    }

    #if !APP_STORE
    private var updateContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading(tr("Aktualizace"), subtitle: tr("Nové verze pohodlně přímo v aplikaci."))
            VStack(alignment: .leading, spacing: 14) {
                Toggle(tr("Automaticky kontrolovat nové verze"), isOn: Binding(
                    get: { updates.automaticallyChecksForUpdates },
                    set: { updates.setAutomaticChecks($0) }
                ))
                .accessibilityIdentifier("automaticUpdateChecks")
                Toggle(tr("Automaticky stahovat a instalovat při ukončení"), isOn: Binding(
                    get: { updates.automaticallyDownloadsUpdates },
                    set: { updates.setAutomaticDownloads($0) }
                ))
                .disabled(!updates.automaticallyChecksForUpdates)
                .accessibilityIdentifier("automaticUpdateDownloads")
                Divider()
                HStack {
                    Button(tr("Zkontrolovat aktualizace…")) {
                        runUpdateAction { updates.checkForUpdates() }
                    }
                        .disabled(!updates.canCheckForUpdates || updates.isBusy)
                        .accessibilityIdentifier("checkForUpdates")
                    Spacer(minLength: 8)
                    if let date = updates.lastCheckDate {
                        Text(date, format: .dateTime.day().month().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                            .help(tr("Poslední kontrola aktualizací"))
                    }
                }
                if updates.hasPendingInstallation {
                    Divider()
                    Label(tr("Aktualizace je připravená k instalaci."), systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(accent)
                    Button(tr("Restartovat a aktualizovat")) {
                        runUpdateAction { updates.installPendingUpdate() }
                    }
                        .disabled(!updates.canInstallUpdate)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 12))
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
            Text(tr("Kontrola probíhá jednou denně, pokud ji povolíte. Stažené aktualizace se ověřují podpisem. Instalace vyčká na dokončení zpracování a potvrzení ukončení rozpracovaných úprav."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if preferences.nativeLanguageRequiresRestart {
                Label(tr("Nový jazyk systémových oken aktualizací se použije po příštím spuštění aplikace."), systemImage: "globe")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func runUpdateAction(_ action: @escaping @MainActor () -> Void) {
        if let performUpdateAction { performUpdateAction(action) }
        else { action() }
    }
    #endif

    private var aboutContent: some View {
        Group {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 6) {
                    Text("LocalioBC").font(.system(size: 28, weight: .bold))
                    Text(tr("Verze %@", version)).font(.callout).foregroundStyle(.secondary)
                    Text(AppDistribution.aboutTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(AppDistribution.aboutDescription)
                Text(tr("Videa se zpracovávají lokálně na vašem Macu. Pro úpravy ani export není potřeba účet nebo internet."))
                    .foregroundStyle(.secondary)
                Text(tr("Volitelně můžete hotové exporty po potvrzení nahrát na vlastní Bunny Storage. Nastavení připojení a přenosy najdete v samostatné části Bunny Storage."))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Co aplikace umí")).font(.system(size: 15, weight: .semibold))
                VStack(spacing: 0) {
                    ForEach(Array(Self.features.enumerated()), id: \.offset) { index, feature in
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(accent)
                                .frame(width: 16, height: 18)
                            Text(tr(feature)).font(.system(size: 12))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        if index < Self.features.count - 1 { Divider().padding(.leading, 41) }
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
            }
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Odkazy a kontakt")).font(.system(size: 15, weight: .semibold))
                VStack(spacing: 8) {
                    contactLink("LocalioBC", detail: "localiobc.mylocalio.com", icon: "film", url: AppDistribution.website.absoluteString)
                    contactLink("LocalioBuzz", detail: "www.localiobuzz.com", icon: "globe", url: "https://www.localiobuzz.com")
                    contactLink("MyLocalio", detail: "mylocalio.com", icon: "globe", url: "https://mylocalio.com")
                    contactLink(tr("Kontakt"), detail: "info@mylocalio.com", icon: "envelope", url: "mailto:info@mylocalio.com")
                }
                Button { showPrivacy = true } label: {
                    Label(tr("Zásady ochrany soukromí"), systemImage: "hand.raised")
                }
                .buttonStyle(.link)
            }
            HStack(spacing: 8) {
                Button(tr("Licence MIT")) { showLicense = true }.buttonStyle(.link)
                Text("© 2026 Localio Labs s.r.o. / LocalioBC contributors").foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    private func heading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func contactLink(_ title: String, detail: String, icon: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    static let features = [
        "Import MP4, MOV a M4V z disku nebo přetažením.",
        "Střih začátku a konce klipů s časovou osou a náhledy.",
        "Zpomalení i zrychlení každého klipu od 0,25× do 4×, včetně exportu.",
        "Ořez 16:9, 9:16, 1:1, 4:5, 4:3 nebo vlastní výřez.",
        "Stejný ořez na jeden klip nebo na všechny klipy najednou.",
        "Změna pořadí a spojení klipů, i s různými rozměry a orientací.",
        "Export do jednoho videa nebo každý klip do samostatného souboru.",
        "MP4 a MOV, kodeky H.264 a HEVC, volitelné omezení rozlišení.",
        "Bezeztrátový export kompatibilního klipu bez změny obrazu.",
        "Předvolby kvality, cílová velikost v MB a odhad výstupní velikosti.",
        "Ztlumení původního zvuku jednotlivých klipů nebo celého videa.",
        "Hudba z LocalioSound, úprava hlasitostí a přizpůsobení délky videa skladbě.",
        "Volitelné nahrání hotových exportů na vlastní Bunny Storage s průběhem, opakováním a CDN odkazy.",
        "České a anglické rozhraní; světlý, tmavý nebo systémový vzhled."
    ]
}

private struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(tr("Zásady ochrany soukromí")).font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("Běžné úpravy a export probíhají na Macu. Aplikace nepoužívá analytické SDK ani reklamní identifikátory."))
                    Text(tr("Při otevření knihovny se spojíte s LocalioSound. Služba obdrží vyhledávací a tvůrčí zadání, například délku, popis a text skladby. Klíč zůstává v Klíčence a slouží k ověření. Záznam použití skladeb je volitelný. Při potvrzeném online exportu se do služby odešle upravený klip a vytvořená skladba může být zveřejněna."))
                    Text(tr("Aplikace přistupuje pouze k souborům a složkám, které vyberete nebo přetáhnete do okna. Dočasné soubory používá pro zpracování videa; nastavení jazyka a vzhledu ukládá lokálně."))
                    Text(tr("Pouze pokud nastavíte Bunny Storage a výslovně spustíte nahrávání, odešle LocalioBC vybrané hotové exporty přes HTTPS do vašeho úložiště Bunny.net. Přenesou se soubory, jejich názvy a technické údaje požadavku včetně IP adresy. Dostupnost přes CDN závisí na nastavení vašeho účtu Bunny.net."))
                    Text(tr("Heslo Storage Zone se ukládá do Klíčenky macOS a při přenosu slouží k ověření u Bunny.net. Nastavení připojení, seznam přenosů a oprávnění k exportovaným souborům se ukládají lokálně, aby bylo možné přenos opakovat. Ukládání a CDN provoz hradíte Bunny.net ze svého účtu."))
                    #if !APP_STORE
                    Text(tr("Pokud zapnete aktualizace nebo ručně zkontrolujete novou verzi, aplikace se spojí s localiobc.mylocalio.com a při stažení s GitHubem. Poskytovatelé připojení mohou zaznamenat IP adresu a technické údaje požadavku včetně verze aplikace. Profilování systému je vypnuté; při kontrole aktualizací se vaše videa ani úpravy neposílají."))
                    #endif
                    Text(tr("Nákupy, platby a případnou diagnostiku App Storu spravuje Apple podle svých zásad. Otevření webového odkazu nebo e-mailu spustí vaši zvolenou aplikaci a řídí se zásadami dané služby."))
                    Text(tr("Pokud nás kontaktujete e-mailem, použijeme údaje z vaší zprávy k vyřízení dotazu. Provozovatel: Localio Labs s.r.o. Kontakt: info@mylocalio.com. Aktualizováno: 15. listopadu 2026."))
                    Link(tr("Úplné zásady na webu"), destination: AppDistribution.privacyURL)
                }
                .font(.body)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button(tr("Zavřít")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(width: 600, height: 470)
    }
}

private struct LicenseView: View {
    @Environment(\.dismiss) private var dismiss
    private var license: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "MIT License" }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(tr("Licence MIT")).font(.title2.bold())
            ScrollView { Text(license).font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            HStack { Spacer(); Button(tr("Zavřít")) { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(width: 640, height: 480)
    }
}

private struct AppearanceOption: View {
    let appearance: AppAppearance
    let selected: Bool
    let accent: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 11) {
                ZStack {
                    miniature(dark: appearance == .dark)
                    if appearance == .system {
                        miniature(dark: true)
                            .mask(HStack(spacing: 0) { Color.clear; Color.black })
                    }
                }
                .frame(height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.12)))
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? accent : Color.secondary)
                    Text(appearance.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(selected ? accent.opacity(0.07) : Color.primary.opacity(hovering ? 0.035 : 0), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? accent : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(appearance.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func miniature(dark: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(0..<3) { _ in Circle().fill(dark ? Color.white.opacity(0.25) : Color.black.opacity(0.18)).frame(width: 4, height: 4) }
                Spacer()
            }
            .padding(6)
            .background(dark ? Color(white: 0.20) : Color(white: 0.93))
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.65)).frame(width: 18)
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(dark ? Color(white: 0.65) : Color(white: 0.5)).frame(width: 36, height: 4)
                    RoundedRectangle(cornerRadius: 2).fill(dark ? Color(white: 0.3) : Color(white: 0.86)).frame(height: 4)
                    RoundedRectangle(cornerRadius: 2).fill(dark ? Color(white: 0.3) : Color(white: 0.86)).frame(height: 4)
                }
            }
            .padding(8)
            .frame(maxHeight: .infinity)
            .background(dark ? Color(white: 0.13) : Color.white)
        }
        .accessibilityHidden(true)
    }
}
