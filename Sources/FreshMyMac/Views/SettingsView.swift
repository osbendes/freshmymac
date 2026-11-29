import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @AppStorage(AppearanceMode.key) private var appearance: AppearanceMode = .dark
    @State private var openCategories: Set<TaskCategory> = []

    var body: some View {
        @Bindable var settings = state.settings

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: L("Ayarlar", "Settings"), subtitle: L("Görünüm, Tek Tık Temizlik, zamanlama ve hakkında", "Appearance, One-Click Clean, scheduling and about")) {}

                VStack(alignment: .leading, spacing: 16) {
                    appearanceCard
                    presetCard(settings)
                    generalCard(settings)
                    scheduleCard(settings)
                    permissionsCard
                    AboutCard()
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
        .onChange(of: appearance) { appearance.apply() }
        .onChange(of: settings.presetTaskIDs) { state.publishWidgetStatus() }
        .onChange(of: settings.language) { state.publishWidgetStatus() }
    }

    // MARK: Kartlar

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("Görünüm", "Appearance"))
            HStack {
                Text(L("Tema", "Theme")).font(Theme.sans(13))
                Spacer()
                Segmented(selection: $appearance, options: AppearanceMode.allCases, title: \.title)
            }
            RowDivider()
            HStack {
                Text(L("Dil", "Language")).font(Theme.sans(13))
                Spacer()
                Segmented(selection: Bindable(state.settings).language, options: AppLanguage.allCases, title: \.title)
            }
        }
        .card(padding: 18)
    }

    private func presetCard(_ settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(L("Tek Tık Temizlik", "One-Click Clean"))
                Spacer()
                Text(Format.bytes(state.presetBytes)).font(Theme.mono(12)).foregroundStyle(Theme.mute)
            }
            Text(L("Masaüstü widget'ı, Genel Bakış, menü çubuğu ve zamanlanmış temizlik bu görevleri çalıştırır. Seçimi widget'a sağ tıklayıp açılan panelden de değiştirebilirsiniz; değişiklik burada da görünür.", "The desktop widget, Overview, the menu bar and scheduled cleanup run these tasks. You can also change them from the widget's right-click panel; changes show up here too."))
                .font(Theme.sans(12))
                .foregroundStyle(Theme.mute)
            SelectAllToggle(ids: state.cleaner.tasks.map(\.id), selection: $settings.presetTaskIDs)
                .padding(.vertical, 4)
            ForEach(TaskCategory.allCases, id: \.self) { category in
                let tasks = state.cleaner.tasks(in: category)
                if !tasks.isEmpty {
                    RowDivider()
                    let isOpen = openCategories.contains(category)
                    HStack(spacing: 10) {
                        SelectAllToggle(title: "", ids: tasks.map(\.id), selection: $settings.presetTaskIDs)
                        Plate(icon: category.icon, color: category.plate, size: 24)
                        Text(category.title).font(Theme.sans(13, .medium))
                        Spacer()
                        Button {
                            openCategories.formSymmetricDifference([category])
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(Theme.sans(11, .bold))
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .foregroundStyle(Theme.mute)
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                    }
                    if isOpen {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(tasks) { task in
                                Toggle(isOn: .membership(task.id, in: $settings.presetTaskIDs)) {
                                    HStack(spacing: 6) {
                                        Text(task.title)
                                        if task.needsPassword {
                                            Image(systemName: "lock.fill").font(Theme.sans(10)).foregroundStyle(Theme.mute)
                                        }
                                    }
                                }
                                .toggleStyle(.check)
                            }
                        }
                        .padding(.leading, 62)
                        .padding(.bottom, 4)
                    }
                }
            }
        }
        .card(padding: 18)
    }

    private func generalCard(_ settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("Genel", "General"))
            Toggle(L("Menü çubuğunda göster", "Show in menu bar"), isOn: $settings.showMenuBarIcon)
            RowDivider()
            Toggle(L("Oturum açılışında başlat", "Launch at login"), isOn: $settings.launchAtLogin)
                .disabled(!AppEnvironment.isBundled)
            if !AppEnvironment.isBundled {
                Text(L("Oturum açılışı, bildirimler ve widget yalnızca .app paketiyle çalışır (scripts/build-app.sh).", "Launch at login, notifications and the widget only work in the .app bundle (scripts/build-app.sh)."))
                    .font(Theme.sans(12)).foregroundStyle(Theme.mute)
            }
            if let error = settings.launchAtLoginError {
                Text(error).font(Theme.sans(12)).foregroundStyle(Theme.onWarn)
            }
        }
        .toggleStyle(.yellowSwitch)
        .font(Theme.sans(13))
        .card(padding: 18)
    }

    private func scheduleCard(_ settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("Zamanlanmış temizlik", "Scheduled cleanup"))
            Toggle(L("Otomatik temizlik", "Automatic cleanup"), isOn: $settings.autoCleanEnabled)
                .toggleStyle(.yellowSwitch)
            RowDivider()
            HStack {
                Text(L("Sıklık", "Frequency"))
                Spacer()
                Segmented(selection: $settings.autoCleanInterval, options: AutoCleanInterval.allCases, title: \.title)
                    .disabled(!settings.autoCleanEnabled)
            }
            RowDivider()
            LabeledContent(L("Son çalışma", "Last run"), value: Format.dateTime(settings.lastAutoClean))
            LabeledContent(L("Sonraki çalışma", "Next run"), value: Format.dateTime(settings.nextAutoClean))
            Text(L("Tek Tık Temizlik ön ayarı çalışır. Yönetici şifresi isteyen görevler (internet önbelleği, bellek) ve açık tarayıcıya bağlı görevler otomatik modda atlanır. Uygulamanın (menü çubuğunda) açık olması gerekir.", "Runs the One-Click Clean preset. Tasks that need an administrator password (internet cache, memory) and tasks that depend on a closed browser are skipped in automatic mode. The app must be running (in the menu bar)."))
                .font(Theme.sans(12))
                .foregroundStyle(Theme.mute)
        }
        .font(Theme.sans(13))
        .card(padding: 18)
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(L("İzinler", "Permissions"))
            AdminPermissionRow()
            RowDivider()
            FullDiskAccessRow()
        }
        .card(padding: 18)
    }

}

/// Ayarlar › Hakkında ve lisanslar (Mekit Lab "Uygulama Bilgileri Şablonu").
private struct AboutCard: View {
    private static let supportEmail = "mekitlab@gmail.com"
    private static let website = URL(string: "https://github.com/osbendes/freshmymac")!

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? L("geliştirme", "development")
    }

    /// Derleme numarası `yyyyMMddHHmm` biçimindeki derleme zamanıdır (scripts/build-app.sh).
    private var buildDate: String? {
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyyMMddHHmm"
        return parser.date(from: build).map { Format.date($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(L("Hakkında ve lisanslar", "About and licenses"))

            HStack(spacing: 12) {
                AppMark(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "FreshMyMac").font(Theme.sans(16, .semibold))
                    Text(L("Sürüm \(version)", "Version \(version)") + (buildDate.map { " · \($0)" } ?? ""))
                        .font(Theme.mono(11, .regular))
                        .foregroundStyle(Theme.mute)
                }
            }
            Text(L("Mac'inizdeki önbellekleri, kayıtları ve gereksiz dosyaları seçtiğiniz kadarıyla, tek tıkla temizleyen küçük bir yardımcı.",
                   "A small helper that clears caches, logs and leftover files on your Mac, as much as you choose, in one click."))
                .font(Theme.sans(13))
                .fixedSize(horizontal: false, vertical: true)

            RowDivider()
            section(L("Geliştirici", "Developer")) {
                Text(verbatim: "Mekit Lab")
                Text(verbatim: "by osbendes").font(Theme.sans(12)).foregroundStyle(Theme.mute)
            }
            section(L("Destek ve geri bildirim", "Support and feedback")) {
                Link(Self.supportEmail, destination: URL(string: "mailto:\(Self.supportEmail)")!)
                    .foregroundStyle(Theme.link)
                Link("github.com/osbendes/freshmymac", destination: Self.website)
                    .foregroundStyle(Theme.link)
            }
            section(L("Gizlilik", "Privacy")) {
                Text(L("FreshMyMac hiçbir veri toplamaz ve internete hiçbir şey göndermez. Tüm tarama ve temizlik işlemleri yalnızca bu Mac'te yapılır.",
                       "FreshMyMac collects no data and sends nothing to the internet. All scanning and cleaning happens only on this Mac."))
            }
            section(L("Açık kaynak ve lisanslar", "Open source and licenses")) {
                Text(L("FreshMyMac: MIT Lisansı", "FreshMyMac: MIT License"))
                Text(L("Yazı tipleri: Geist ve Geist Mono (SIL Open Font License 1.1)", "Fonts: Geist and Geist Mono (SIL Open Font License 1.1)"))
            }
            Text(L("Vibe coding ile geliştirildi.", "Built with vibe coding."))
                .font(Theme.sans(12))
                .foregroundStyle(Theme.mute)

            RowDivider()
            // Alt imza: Mekit işareti yalnızca burada ve küçük boyutta.
            HStack(spacing: 8) {
                MekitMark(height: 16)
                Text(verbatim: "FreshMyMac by Mekit Lab")
                    .font(Theme.mono(11, .regular))
                    .foregroundStyle(Theme.mute)
            }
        }
        .tint(Theme.link)
        .card(padding: 18)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.mono(11, .medium)).foregroundStyle(Theme.mute)
            VStack(alignment: .leading, spacing: 2) { content() }
                .font(Theme.sans(13))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Seçili seçeneği yüzey tonu ve sarı işaretle gösteren bölümlü seçici.
struct Segmented<Option: Hashable>: View {
    @Binding var selection: Option
    let options: [Option]
    let title: KeyPath<Option, String>
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let active = option == selection
                Button(option[keyPath: title]) { selection = option }
                    .buttonStyle(.plain)
                    .font(Theme.sans(12, active ? .semibold : .medium))
                    .foregroundStyle(active ? Theme.fg : Theme.mute)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(active ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: Mekit.radiusSmall))
                    // Seçili seçenek sarı işaretle belirtilir.
                    .overlay(alignment: .bottom) {
                        if active { Capsule().fill(Theme.sparkText).frame(width: 12, height: 2).padding(.bottom, 1) }
                    }
                    .contentShape(Rectangle())
            }
        }
        .padding(3)
        .background(Theme.bg, in: RoundedRectangle(cornerRadius: Mekit.radiusMedium))
        .overlay(RoundedRectangle(cornerRadius: Mekit.radiusMedium).strokeBorder(Theme.line))
        .opacity(enabled ? 1 : 0.45)
    }
}
