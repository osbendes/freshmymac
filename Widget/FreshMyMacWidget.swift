import AppIntents
import AppKit
import SwiftUI
import WidgetKit

// Masaüstü widget'ı. Sandbox içinde çalışır; temizliği kendisi yapmaz. Düğmeler `WidgetCleanIntent`
// ile isteği uygulamaya öne getirmeden iletir; uygulama ilerleyişi `WidgetPhase` dosyasına yazar ve
// widget "temizleniyor" animasyonunu ve sonucu ondan çizer. Büyük boydaki seçim kutuları ortak ön ayar
// dosyasını (PresetStore) doğrudan günceller; küçük/orta boy, sağ tık › "Widget'ı Düzenle" ile kendi
// görevlerini seçebilir.

// MARK: - Etkileşim

struct ToggleTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle cleanup task"
    static let isDiscoverable = false

    @Parameter(title: "Task")
    var taskID: String

    init() {}
    init(taskID: String) { self.taskID = taskID }

    func perform() async throws -> some IntentResult {
        PresetStore.toggle(taskID)
        return .result()
    }
}

/// Widget düğmesi: temizlik isteğini uygulamaya iletir. Uygulama kapalıysa arka planda (penceresiz) başlar,
/// açıksa öne gelmeden işler.
struct WidgetCleanIntent: AppIntent {
    static let title: LocalizedStringResource = "Run cleanup"
    static let isDiscoverable = false

    @Parameter(title: "Action")
    var action: String

    /// Virgülle ayrılmış görevler; boşsa uygulamadaki Tek Tık ön ayarı.
    @Parameter(title: "Tasks")
    var taskList: String

    init() {}
    init(_ action: WidgetRequest.Action, taskIDs: [String]? = nil) {
        self.action = action.rawValue
        self.taskList = taskIDs?.joined(separator: ",") ?? ""
    }

    func perform() async throws -> some IntentResult {
        let request = WidgetRequest(
            action: WidgetRequest.Action(rawValue: action) ?? .clean,
            taskIDs: taskList.isEmpty ? nil : taskList.split(separator: ",").map(String.init)
        )
        // Widget hemen "temizleniyor" görünümüne geçsin; ilerleyişi bundan sonra uygulama yazar.
        WidgetPhase(kind: .requested).save()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        do {
            try await NSWorkspace.shared.open(request.url, configuration: configuration)
        } catch {
            syncLanguage(WidgetStatus.load())
            WidgetPhase(kind: .failed, message: L("FreshMyMac açılamadı.", "Couldn't open FreshMyMac.")).save()
        }
        return .result()
    }
}

// MARK: - Yapılandırma (sağ tık › Widget'ı Düzenle)

/// Panelde her temizlik görevi için doğrudan görünen bir anahtar. Varsayılanlar `PresetStore.defaultIDs`
/// ile aynıdır, widget ilk eklendiği andan itibaren açık görünür. (Dinamik bir görev listesi macOS'ta
/// kapalı bir "Seç" menüsü olarak çizildiği ve seçimleri panelde göstermediği için tek tek anahtarlar.)
struct CleanConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "One-Click Clean"
    static let description = IntentDescription("Choose what this widget cleans.")

    @Parameter(title: "App caches", default: true)
    var userCaches: Bool

    @Parameter(title: "User logs", default: true)
    var userLogs: Bool

    @Parameter(title: "Trash", default: false)
    var trash: Bool

    @Parameter(title: "Browser caches", default: true)
    var browserCaches: Bool

    @Parameter(title: "Browser history", default: false)
    var browserHistory: Bool

    @Parameter(title: "Browser cookies", default: false)
    var browserCookies: Bool

    @Parameter(title: "Internet cache (flushdns)", default: true)
    var internetCache: Bool

    @Parameter(title: "Quick Look thumbnails", default: true)
    var quickLook: Bool

    @Parameter(title: "Free up memory", default: false)
    var memory: Bool

    @Parameter(title: "Xcode DerivedData", default: false)
    var derivedData: Bool

    @Parameter(title: "Unavailable simulators", default: false)
    var simulators: Bool

    @Parameter(title: "Homebrew cleanup", default: false)
    var homebrew: Bool

    @Parameter(title: "npm cache", default: false)
    var npmCache: Bool

    init() {}

    /// Açık anahtarların görev kimlikleri (bu Mac'te bulunmayan görevleri uygulama yok sayar).
    var selectedIDs: [String] {
        [
            (userCaches, "user-caches"),
            (userLogs, "user-logs"),
            (trash, "trash"),
            (browserCaches, "browser-caches"),
            (browserHistory, "browser-history"),
            (browserCookies, "browser-cookies"),
            (internetCache, "dns-flush"),
            (quickLook, "quicklook"),
            (memory, "purge-ram"),
            (derivedData, "xcode-derived"),
            (simulators, "simulators"),
            (homebrew, "homebrew"),
            (npmCache, "npm-cache"),
        ]
        .filter(\.0)
        .map(\.1)
    }
}

/// Widget, uygulamanın seçtiği dilde görünür (durum dosyasındaki `language`).
private func syncLanguage(_ status: WidgetStatus?) {
    L10n.language = status?.language ?? .system
}

// MARK: - Zaman çizelgesi

struct StatusEntry: TimelineEntry {
    let date: Date
    let status: WidgetStatus
    let preset: Set<String>
    /// Bu widget'a özel görevler (yapılandırmadan); `nil` ise ön ayar.
    var custom: [String]?
    /// Bu girişte gösterilecek temizlik aşaması (sürüyor ya da sonuç); `nil` ise olağan görünüm.
    var phase: WidgetPhase?
    /// Temizlik 10 saniyeyi geçtiyse geçen süre sayacı bu andan sayar.
    var elapsedFrom: Date?

    func at(_ date: Date, phase: WidgetPhase?, elapsedFrom: Date? = nil) -> StatusEntry {
        StatusEntry(date: date, status: status, preset: preset, custom: custom, phase: phase, elapsedFrom: elapsedFrom)
    }

    var isRunning: Bool { phase?.isRunning == true && (phase?.kind == .requested || phase?.kind == .cleaning) }

    var activeIDs: Set<String> { custom.map(Set.init) ?? preset }
    var presetBytes: Int64 { status.presetBytes(activeIDs) }
    var selectedCount: Int { status.tasks.filter { activeIDs.contains($0.id) }.count }
    var needsPassword: Bool { status.tasks.contains { $0.needsPassword && activeIDs.contains($0.id) } }

    static func current(custom: [String]? = nil) -> StatusEntry {
        let status = WidgetStatus.load() ?? WidgetStatus()
        syncLanguage(status)
        return StatusEntry(date: .now, status: status, preset: PresetStore.load() ?? PresetStore.defaultIDs, custom: custom)
    }

    static var placeholder: StatusEntry {
        syncLanguage(WidgetStatus.load())
        return StatusEntry(
            date: .now,
            status: WidgetStatus(tasks: [
                .init(id: "user-caches", title: L("Uygulama Önbelleği", "App Cache"), icon: "archivebox", bytes: 2_400_000_000, needsPassword: false),
                .init(id: "user-logs", title: L("Günlükler", "Logs"), icon: "doc.text", bytes: 300_000_000, needsPassword: false),
                .init(id: "browser-caches", title: L("Tarayıcı Önbelleği", "Browser Cache"), icon: "globe", bytes: 900_000_000, needsPassword: false),
                .init(id: "dns-flush", title: L("İnternet Önbelleği", "Internet Cache"), icon: "network", bytes: nil, needsPassword: false),
            ]),
            preset: PresetStore.defaultIDs
        )
    }

    /// Ölçüm: macOS zaman çizelgesi girişlerini ancak birkaç saniyede bir ilerletiyor; bu yüzden hareket
    /// sistemin kendisinin akıcı çizdiği öğelerle yapılır (zamanlayıcı halkası ve süre sayacı), girişler
    /// yalnızca aşama değişimleri için kullanılır: sürüyor → 10 sn sonra sayaçlı → sonuç → olağan görünüm.
    static func timeline(custom: [String]?) -> Timeline<StatusEntry> {
        let base = current(custom: custom)
        let now = Date.now
        let normalRefresh = now.addingTimeInterval(30 * 60)
        guard let phase = WidgetPhase.load() else { return Timeline(entries: [base], policy: .after(normalRefresh)) }
        let started = phase.startedAt ?? phase.date

        if phase.isRunning {
            let showElapsedAt = started.addingTimeInterval(RingTiming.showElapsedAfter)
            if now >= showElapsedAt {
                return Timeline(entries: [base.at(now, phase: phase, elapsedFrom: started)], policy: .after(now.addingTimeInterval(60)))
            }
            return Timeline(entries: [base.at(now, phase: phase), base.at(showElapsedAt, phase: phase, elapsedFrom: started)],
                            policy: .after(now.addingTimeInterval(60)))
        }

        guard phase.kind == .done || phase.kind == .failed else {
            return Timeline(entries: [base], policy: .after(normalRefresh))
        }
        // Sonuç en az birkaç saniye görünsün (widget geç yenilenmiş olabilir).
        let resultEnd = max(phase.date.addingTimeInterval(WidgetPhase.resultDuration), now.addingTimeInterval(4))
        if now >= phase.date.addingTimeInterval(WidgetPhase.resultDuration + 30) {
            return Timeline(entries: [base], policy: .after(normalRefresh))
        }
        return Timeline(entries: [base.at(now, phase: phase), base.at(resultEnd, phase: nil)], policy: .after(normalRefresh))
    }
}

enum RingTiming {
    /// Halkanın bir kez dolma süresi; ilk 10 sn'de sayaç olmadan akıcı biçimde dolar.
    static let showElapsedAfter: TimeInterval = 10
    /// 10 sn'den sonra halka bu sürede yavaşça yeniden dolar (temizlik sürdükçe hareket devam etsin).
    static let longCycle: TimeInterval = 50
}

/// Küçük/orta boy: sağ tıktaki yapılandırmayla.
struct ConfigurableProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { .placeholder }

    func snapshot(for configuration: CleanConfigIntent, in context: Context) async -> StatusEntry {
        let entry = StatusEntry.current()
        return entry.status.tasks.isEmpty ? .placeholder : entry
    }

    func timeline(for configuration: CleanConfigIntent, in context: Context) async -> Timeline<StatusEntry> {
        PanelSync.apply(configuration, family: context.family)
        return StatusEntry.timeline(custom: nil)
    }
}

/// Paneldeki anahtarlar, uygulamadaki Tek Tık ön ayarını düzenler: widget her zaman ön ayarı gösterir ve
/// temizler. macOS uygulamaların bir widget'ın panel ayarını değiştirmesine izin vermediği için eşitleme tek
/// yönlüdür; bu yüzden panelin tamamı değil yalnızca değiştirilen anahtarlar ön ayara uygulanır. Böylece
/// uygulamada sonradan yapılan bir değişiklik, panel eski durumu gösterse bile ezilmez.
enum PanelSync {
    static func apply(_ configuration: CleanConfigIntent, family: WidgetFamily) {
        let key = "panelSelection.\(family)"
        let defaults = UserDefaults.standard
        let current = Set(configuration.selectedIDs)
        defer { defaults.set(current.sorted(), forKey: key) }
        // İlk görüş (widget yeni eklendi) bir düzenleme değil; yalnızca hatırlanır.
        guard let previous = defaults.stringArray(forKey: key).map(Set.init), previous != current else { return }
        var preset = PresetStore.load() ?? PresetStore.defaultIDs
        preset.formUnion(current.subtracting(previous))
        preset.subtract(previous.subtracting(current))
        PresetStore.save(preset)
        // Büyük widget ve uygulama da yeni seçimi göstersin.
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Büyük boy: seçimi widget'ın üzerindeki kutularla yapılır, yapılandırması yok.
struct PickerProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        let entry = StatusEntry.current()
        completion(entry.status.tasks.isEmpty ? .placeholder : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        completion(StatusEntry.timeline(custom: nil))
    }
}


// MARK: - Renkler

/// Uygulamadaki `Theme` ile aynı "Warm Modern Utility" paleti. Widget ayrı süreçte çizildiği için
/// dinamik NSColor yerine renk şemasına göre seçilir.
private struct Palette {
    let dark: Bool
    /// Başka bir uygulama öndeyken macOS masaüstü widget'larını tek renkli (vibrant) çizer: renkler
    /// parlaklığa göre saydamlığa çevrilir. Sarı zemin beyaza, koyu yazı görünmezliğe döner; bu modda
    /// içerik beyaz tonlarla çizilir.
    let monochrome: Bool

    init(_ scheme: ColorScheme, _ mode: WidgetRenderingMode = .fullColor) {
        dark = scheme == .dark
        monochrome = mode != .fullColor
    }

    // Renkler Mekit değişkenlerinden (mekitlab-renkler.css); widget sistem görünümünü izler.
    var bg: Color { token(Mekit.bg) }
    var card: Color { monochrome ? .white.opacity(0.08) : token(Mekit.surface) }
    var fg: Color { monochrome ? .white : token(Mekit.text) }
    var mute: Color { monochrome ? .white.opacity(0.6) : token(Mekit.muted) }
    var line: Color { monochrome ? .white.opacity(0.15) : token(Mekit.line) }
    var tint: Color { monochrome ? .white.opacity(0.12) : token(Mekit.line) }
    /// Ana eylem: spark sarısı dolgu, koyu yazı.
    var acc: Color { monochrome ? .white.opacity(0.18) : token(Mekit.spark) }
    var onAcc: Color { monochrome ? .white : token(Mekit.onSpark) }
    /// İkincil vurgu: kil metni.
    var link: Color { monochrome ? .white.opacity(0.8) : token(Mekit.clayText) }
    var okSoft: Color { monochrome ? .white.opacity(0.18) : token(Mekit.spark, opacity: 0.14) }
    var onOk: Color { monochrome ? .white : token(Mekit.sparkText) }
    var warnSoft: Color { monochrome ? .white.opacity(0.18) : token(Mekit.clay, opacity: 0.14) }
    var onWarn: Color { monochrome ? .white : token(Mekit.clayText) }

    private func token(_ token: Mekit.Token, opacity: Double = 1) -> Color {
        Mekit.color(token.value(dark: dark), opacity: opacity)
    }
}

// MARK: - Görünümler

struct QuickCleanWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall: SmallView(entry: entry)
            case .systemLarge: LargeView(entry: entry)
            default: MediumView(entry: entry)
            }
        }
        .font(Mekit.sans(13))
        .environment(\.locale, L10n.locale)
    }
}

private struct WidgetBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    var body: some View { Palette(scheme, renderingMode).bg }
}

/// Aşamaya göre büyük düğmenin içi: ✨ Temizle → dönen halka → ✓ sonuç.
private struct PhaseTile: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry
    var iconSize: CGFloat = 36

    var body: some View {
        let p = Palette(scheme, renderingMode)
        ZStack {
            RoundedRectangle(cornerRadius: Mekit.radiusLarge, style: .continuous)
                .fill(fill(p))
            Group {
                if entry.isRunning, let phase = entry.phase {
                    VStack(spacing: 8) {
                        TimerRing(started: phase.startedAt ?? phase.date, elapsedFrom: entry.elapsedFrom, color: p.onAcc, size: iconSize + 8)
                        ElapsedLabel(elapsedFrom: entry.elapsedFrom, font: Mekit.sans(14, .bold))
                    }
                    .foregroundStyle(p.onAcc)
                } else {
                    switch entry.phase?.kind {
                    case .done?:
                        VStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill").font(Mekit.sans(iconSize, .semibold))
                            if let freed = entry.phase?.freedBytes {
                                Text(bytes(freed))
                                    .font(Mekit.sans(17, .bold))
                                    .contentTransition(.numericText())
                            } else {
                                Text(L("Tamam", "Done")).font(Mekit.sans(17, .bold))
                            }
                        }
                        .foregroundStyle(p.onOk)
                    case .failed?:
                        VStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(Mekit.sans(iconSize - 6, .semibold))
                            Text(L("Tekrar dene", "Try again")).font(Mekit.sans(14, .bold))
                        }
                        .foregroundStyle(p.onWarn)
                    default:
                        VStack(spacing: 6) {
                            Image(systemName: "sparkles").font(Mekit.sans(iconSize, .semibold))
                            Text(L("Temizle", "Clean")).font(Mekit.sans(17, .bold))
                        }
                        .foregroundStyle(p.onAcc)
                    }
                }
            }
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .id(entry.isRunning ? "running" : (entry.phase?.kind.rawValue ?? "idle"))
        }
    }

    private func fill(_ p: Palette) -> Color {
        guard !entry.isRunning else { return p.acc }
        switch entry.phase?.kind {
        case .done?: return p.okSoft
        case .failed?: return p.warnSoft
        default: return p.acc
        }
    }
}

/// Sayaçsız halka: sistemin zamanlayıcı halkası, widget'ın kendi animasyonundan bağımsız olarak akıcı dolar.
/// İlk 10 sn'de bir kez dolar; temizlik sürüyorsa yavaşça yeniden dolmaya devam eder.
private struct TimerRing: View {
    let started: Date
    let elapsedFrom: Date?
    let color: Color
    let size: CGFloat

    var body: some View {
        let range: ClosedRange<Date> = elapsedFrom == nil
            ? started...started.addingTimeInterval(RingTiming.showElapsedAfter)
            : started.addingTimeInterval(RingTiming.showElapsedAfter)...started.addingTimeInterval(RingTiming.showElapsedAfter + RingTiming.longCycle)
        ProgressView(timerInterval: range, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            .progressViewStyle(.circular)
            .tint(color)
            .frame(width: size, height: size)
    }
}

/// Halkanın altındaki yazı: ilk 10 sn "Temizleniyor…", sonra canlı süre sayacı.
private struct ElapsedLabel: View {
    let elapsedFrom: Date?
    let font: Font

    var body: some View {
        Group {
            if let from = elapsedFrom {
                Text(from, style: .timer).monospacedDigit()
            } else {
                Text(L("Temizleniyor…", "Cleaning…"))
            }
        }
        .font(font)
    }
}

/// Aşamaya göre alttaki kısa not.
private func phaseCaption(_ entry: StatusEntry) -> String {
    guard let phase = entry.phase else {
        if entry.selectedCount == 0 { return L("Sağ tık › görev seçin", "Right-click › choose tasks") }
        return entry.presetBytes > 0
            ? L("≈ \(bytes(entry.presetBytes)) kazanç", "≈ \(bytes(entry.presetBytes)) to free")
            : L("\(entry.selectedCount) görev hazır", "\(entry.selectedCount) tasks ready")
    }
    switch phase.kind {
    case .requested, .cleaning:
        return entry.elapsedFrom != nil
            ? L("Devam ediyor…", "Still working…")
            : L("Arka planda temizleniyor", "Cleaning in the background")
    case .done: return phase.freedBytes.map { L("\(bytes($0)) boşaltıldı", "\(bytes($0)) freed") } ?? (phase.message ?? L("Tamamlandı", "Done"))
    case .failed: return phase.message ?? L("Temizlik başarısız", "Cleanup failed")
    }
}

/// Sade: tek büyük düğme, altında küçük kazanç notu. Uygulama penceresi açılmaz.
private struct SmallView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        let p = Palette(scheme, renderingMode)
        VStack(spacing: 8) {
            Button(intent: WidgetCleanIntent(.clean, taskIDs: entry.custom)) {
                PhaseTile(entry: entry)
            }
            .buttonStyle(.plain)
            .disabled(entry.phase?.isRunning == true || entry.selectedCount == 0)
            Text(phaseCaption(entry))
                .font(Mekit.sans(11, .medium))
                .foregroundStyle(p.mute)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
        }
    }
}

private struct MediumView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        let p = Palette(scheme, renderingMode)
        HStack(alignment: .top, spacing: 14) {
            Button(intent: WidgetCleanIntent(.clean, taskIDs: entry.custom)) {
                PhaseTile(entry: entry, iconSize: 30)
            }
            .buttonStyle(.plain)
            .disabled(entry.phase?.isRunning == true || entry.selectedCount == 0)
            .frame(width: 130)

            VStack(alignment: .leading, spacing: 4) {
                Header()
                Spacer(minLength: 0)
                Text(entry.phase?.freedBytes.map(bytes) ?? bytes(entry.presetBytes))
                    .font(Mekit.mono(26, .bold))
                    .foregroundStyle(p.fg)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                Text(entry.phase?.freedBytes != nil ? L("boşaltıldı", "freed") : L("temizlenebilir", "cleanable"))
                    .font(Mekit.sans(11)).foregroundStyle(p.mute)
                Spacer(minLength: 0)
                Text(entry.phase == nil
                     ? (entry.selectedCount == 0
                        ? L("Sağ tık › görev seçin", "Right-click › choose tasks")
                        : L("\(entry.selectedCount) görev seçili", "\(entry.selectedCount) tasks selected"))
                     : phaseCaption(entry))
                    .font(Mekit.sans(10)).foregroundStyle(p.mute)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Button(intent: WidgetCleanIntent(.flushdns)) {
                    Pill(title: L("İnternet Önbelleği", "Internet Cache"), systemImage: "network", primary: false)
                }
                .buttonStyle(.plain)
                .disabled(entry.phase?.isRunning == true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Seçim kutularıyla ön ayarı düzenleyip seçilenleri temizler.
private struct LargeView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        let p = Palette(scheme, renderingMode)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Header()
                Spacer()
                Text("\(entry.selectedCount) / \(entry.status.tasks.count)")
                    .font(Mekit.sans(11, .bold))
                    .foregroundStyle(p.fg)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(p.tint, in: RoundedRectangle(cornerRadius: Mekit.radiusSmall, style: .continuous))
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(entry.status.tasks) { task in
                    TaskToggle(task: task, isOn: entry.preset.contains(task.id))
                }
            }
            .padding(12)
            .background(p.card, in: RoundedRectangle(cornerRadius: Mekit.radiusMedium, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Mekit.radiusMedium, style: .continuous).strokeBorder(p.line))

            Spacer(minLength: 0)

            Button(intent: WidgetCleanIntent(.clean)) {
                LargeCleanButton(entry: entry)
            }
            .buttonStyle(.plain)
            .disabled(entry.selectedCount == 0 || entry.phase?.isRunning == true)

            HStack {
                LastClean(status: entry.status)
                Spacer()
                if entry.needsPassword {
                    Label(L("Şifre istenebilir", "May ask for password"), systemImage: "lock.fill")
                        .font(Mekit.sans(10)).foregroundStyle(p.mute)
                }
            }
        }
    }
}

/// Büyük boydaki geniş düğme; aşamaya göre "Temizleniyor…" ya da "✓ X boşaltıldı" olur.
private struct LargeCleanButton: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: StatusEntry

    var body: some View {
        let p = Palette(scheme, renderingMode)
        HStack(spacing: 8) {
            if entry.isRunning, let phase = entry.phase {
                TimerRing(started: phase.startedAt ?? phase.date, elapsedFrom: entry.elapsedFrom, color: p.onAcc, size: 16)
                ElapsedLabel(elapsedFrom: entry.elapsedFrom, font: Mekit.sans(13, .semibold))
            } else {
            switch entry.phase?.kind {
            case .requested?, .cleaning?:
                Image(systemName: "sparkles")
                Text(L("Temizleniyor…", "Cleaning…"))
            case .done?:
                Image(systemName: "checkmark.circle.fill")
                Text(phaseCaption(entry)).contentTransition(.numericText())
            case .failed?:
                Image(systemName: "exclamationmark.triangle.fill")
                Text(phaseCaption(entry))
            case nil:
                Image(systemName: "sparkles")
                Text(entry.presetBytes > 0
                     ? L("Seçilenleri Temizle · \(bytes(entry.presetBytes))", "Clean Selected · \(bytes(entry.presetBytes))")
                     : L("Seçilenleri Temizle", "Clean Selected"))
            }
            }
        }
        .font(Mekit.sans(13, .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(background(p), in: RoundedRectangle(cornerRadius: Mekit.radiusMedium, style: .continuous))
        .foregroundStyle(foreground(p))
        .transition(.opacity)
        .id(entry.isRunning ? "running" : (entry.phase?.kind.rawValue ?? "idle"))
    }

    private func background(_ p: Palette) -> Color {
        guard !entry.isRunning else { return p.acc }
        switch entry.phase?.kind {
        case .done?: return p.okSoft
        case .failed?: return p.warnSoft
        default: return p.acc
        }
    }

    private func foreground(_ p: Palette) -> Color {
        guard !entry.isRunning else { return p.onAcc }
        switch entry.phase?.kind {
        case .done?: return p.onOk
        case .failed?: return p.onWarn
        default: return p.onAcc
        }
    }
}

private struct TaskToggle: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let task: WidgetStatus.TaskInfo
    let isOn: Bool

    var body: some View {
        let p = Palette(scheme, renderingMode)
        Toggle(isOn: isOn, intent: ToggleTaskIntent(taskID: task.id)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(task.title)
                    .font(Mekit.sans(12, .medium))
                    .foregroundStyle(p.fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Group {
                    if let size = task.bytes, size > 0 {
                        Text(bytes(size))
                    } else if task.needsPassword {
                        Text(L("şifre ister", "needs password"))
                    } else {
                        Text(" ")
                    }
                }
                .font(Mekit.sans(10))
                .foregroundStyle(p.mute)
            }
        }
        .toggleStyle(CheckToggleStyle(palette: p))
    }
}

/// Uygulamadaki sarı onay kutusunun widget karşılığı. Dokunuşu sistem `intent` ile işler.
private struct CheckToggleStyle: ToggleStyle {
    let palette: Palette

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: Mekit.radiusSmall, style: .continuous)
                .fill(configuration.isOn ? palette.acc : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: Mekit.radiusSmall, style: .continuous)
                        .strokeBorder(configuration.isOn ? Color.clear : palette.mute.opacity(0.6), lineWidth: 1.5)
                )
                .overlay {
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(Mekit.sans(9, .heavy))
                            .foregroundStyle(palette.onAcc)
                    }
                }
                .frame(width: 16, height: 16)
            configuration.label
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct Header: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let p = Palette(scheme, renderingMode)
        HStack(spacing: 6) {
            if p.monochrome {
                Image(systemName: "sparkles").font(Mekit.sans(11, .semibold)).foregroundStyle(p.fg).frame(width: 20, height: 20)
            } else {
                AppMark(size: 20)
            }
            Text("FreshMyMac")
                .font(Mekit.sans(13, .semibold))
                .foregroundStyle(p.fg)
        }
    }
}

private struct LastClean: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let status: WidgetStatus

    var body: some View {
        let p = Palette(scheme, renderingMode)
        if let date = status.lastCleanDate {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Son temizlik", "Last cleanup")).font(Mekit.sans(10)).foregroundStyle(p.mute)
                Group {
                    if L10n.isTurkish {
                        Text("\(date, style: .relative) önce · \(bytes(status.lastFreedBytes ?? 0))")
                    } else {
                        Text("\(date, style: .relative) ago · \(bytes(status.lastFreedBytes ?? 0))")
                    }
                }
                .font(Mekit.sans(10, .medium))
                .foregroundStyle(p.fg)
            }
        } else {
            Text(L("Henüz temizlik yapılmadı", "No cleanup yet")).font(Mekit.sans(10)).foregroundStyle(p.mute)
        }
    }
}

private struct Pill: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let title: String
    let systemImage: String
    let primary: Bool
    var large = false

    var body: some View {
        let p = Palette(scheme, renderingMode)
        Label(title, systemImage: systemImage)
            .font(Mekit.sans(large ? 13 : 12, .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, large ? 10 : 8)
            .background(primary ? p.acc : p.tint, in: RoundedRectangle(cornerRadius: Mekit.radiusMedium, style: .continuous))
            .foregroundStyle(primary ? p.onAcc : p.link)
    }
}

private func bytes(_ value: Int64) -> String {
    value.formatted(.byteCount(style: .file).locale(L10n.locale))
}

// MARK: - Widget

/// Küçük ve orta boy: tek tıkla temizlik; sağ tık › "Widget'ı Düzenle" ile görevleri seçilebilir.
struct QuickCleanWidget: Widget {
    var body: some WidgetConfiguration {
        syncLanguage(WidgetStatus.load())
        return AppIntentConfiguration(kind: "QuickClean", intent: CleanConfigIntent.self, provider: ConfigurableProvider()) { entry in
            QuickCleanWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
        }
        .configurationDisplayName(L("Tek Tık Temizlik", "One-Click Clean"))
        .description(L("Tek tıkla, uygulama penceresi açılmadan temizler. Temizlenecekleri aşağıdan açıp kapatın.",
                       "Cleans with one click, without opening the app window. Turn on what to clean below."))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Büyük boy: görevler widget'ın üzerindeki kutularla seçilir (uygulamadaki Tek Tık ön ayarı).
struct TaskPickerWidget: Widget {
    var body: some WidgetConfiguration {
        syncLanguage(WidgetStatus.load())
        return StaticConfiguration(kind: "QuickCleanPicker", provider: PickerProvider()) { entry in
            QuickCleanWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
        }
        .configurationDisplayName(L("Tek Tık Temizlik · Görevler", "One-Click Clean · Tasks"))
        .description(L("Temizlenecek görevleri doğrudan masaüstünden seçin ve tek tıkla temizleyin.",
                       "Pick the tasks right on the desktop and clean them with one click."))
        .supportedFamilies([.systemLarge])
    }
}

@main
struct FreshMyMacWidgets: WidgetBundle {
    init() { Mekit.registerFonts() }

    var body: some Widget {
        QuickCleanWidget()
        TaskPickerWidget()
    }
}
