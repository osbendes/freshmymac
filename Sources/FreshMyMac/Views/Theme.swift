import AppKit
import SwiftUI

/// Mekit Lab arayüz kuralları: koyu zemin (varsayılan) ya da krem açık tema, tek sarı ana eylem,
/// kil ikincil vurgu. Değerler `Mekit` (mekitlab-renkler.css) dosyasından gelir; burada hex yazılmaz.
/// Renkler sistem görünümüne ve uygulamadaki tema seçimine göre açık/koyu değişir.
enum Theme {
    static func ns(_ token: Mekit.Token, alpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = token.value(dark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
    }

    private static func color(_ token: Mekit.Token, alpha: CGFloat = 1) -> Color { Color(nsColor: ns(token, alpha: alpha)) }

    /// Kenar çubuğu ve pencere zemini (--bg).
    static let bg = color(Mekit.bg)
    /// İçerik alanı zemini.
    static let content = color(Mekit.bg)
    /// Kart ve panel (--surface).
    static let card = color(Mekit.surface)
    static let fg = color(Mekit.text)
    static let mute = color(Mekit.muted)
    static let dim = color(Mekit.dim)
    static let line = color(Mekit.line)
    /// Spark sarısı: yalnızca ana eylem dolgusu ve seçim işareti. Üzerindeki metin `onAcc` rengindedir.
    static let acc = color(Mekit.spark)
    static let onAcc = color(Mekit.onSpark)
    /// Sarının metin hâli (açık temada koyu altın).
    static let sparkText = color(Mekit.sparkText)
    /// Kil: ikincil vurgu dolgusu (ilerleme, pay çubukları).
    static let clay = color(Mekit.clay)
    /// Bağlantılar ve ikincil düğme metni (kil metni).
    static let link = color(Mekit.clayText)
    /// İkincil düğme, seçici izi ve etiket zemini.
    static let tint = color(Mekit.line)
    static let focus = color(Mekit.focusRing)
    /// Durumlar ayrı renk getirmez: olumlu durum sarı metin, uyarı kil metnidir.
    static let okSoft = color(Mekit.spark, alpha: 0.14)
    static let onOk = color(Mekit.sparkText)
    static let warnSoft = color(Mekit.clay, alpha: 0.14)
    static let onWarn = color(Mekit.clayText)
    /// Simge ve dosya türü plakası (kart içinde zemin tonu).
    static let plate = color(Mekit.bg)

    /// Dosya türü plakası; türler renkle değil, üzerindeki uzantıyla ayrılır.
    static func typeColor(_ name: String) -> Color { plate }

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Mekit.sans(size, weight) }

    /// Etiket, dosya boyutu, zaman: Geist Mono.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { Mekit.mono(size, weight) }
}

extension TaskCategory {
    var plate: Color { Theme.plate }
}

// MARK: - Tema seçimi

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "appearanceMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("Sistem", "System")
        case .light: L("Açık", "Light")
        case .dark: L("Koyu", "Dark")
        }
    }

    /// `preferredColorScheme(nil)` macOS'ta sisteme geri dönmüyor; görünüm uygulama genelinde ayarlanır.
    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    @MainActor static func applyStored() {
        (AppearanceMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .dark).apply()
    }
}

// MARK: - Bileşenler

/// Düğme: ekrandaki tek ana eylem sarı dolgu + koyu yazı; diğerleri kil metinli ikincil düğme.
struct PillButton: ButtonStyle {
    var primary = false
    var large = false
    /// Bulunduğu genişliği doldurur (menü çubuğu penceresindeki düğmeler).
    var fill = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Mekit.radiusMedium)
        configuration.label
            .font(Theme.sans(large ? 13 : 12, .semibold))
            .foregroundStyle(primary && enabled ? Theme.onAcc : (enabled ? Theme.link : Theme.mute))
            .lineLimit(1).fixedSize()
            .frame(maxWidth: fill ? .infinity : nil)
            .padding(.horizontal, large ? 16 : 12).padding(.vertical, large ? 8 : 6)
            // Pasif ana düğme saydam sarı yerine nötr tonla çizilir (koyu temada zeytin rengine dönmesin).
            .background(primary && enabled ? Theme.acc : Theme.card, in: shape)
            .overlay(shape.strokeBorder(primary && enabled ? Color.clear : Theme.line))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.7)
            .contentShape(shape)
    }
}

extension ButtonStyle where Self == PillButton {
    static var pill: PillButton { PillButton() }
    static var pillPrimary: PillButton { PillButton(primary: true) }
}

/// Seçili olunca sarı dolgulu onay kutusu; kısmi seçimde çizgi gösterir.
struct CheckStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                let on = configuration.isOn || configuration.isMixed
                let shape = RoundedRectangle(cornerRadius: Mekit.radiusSmall)
                shape
                    .fill(on ? Theme.acc : Color.clear)
                    .overlay(shape.strokeBorder(on ? Color.clear : Theme.dim, lineWidth: 1.5))
                    .overlay {
                        if on {
                            Image(systemName: configuration.isMixed ? "minus" : "checkmark")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(Theme.onAcc)
                        }
                    }
                    .frame(width: 16, height: 16)
                configuration.label
                    .font(Theme.sans(13))
                    .foregroundStyle(Theme.fg)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
    }
}

extension ToggleStyle where Self == CheckStyle {
    static var check: CheckStyle { CheckStyle() }
}

/// Açıkken sarı izli anahtar.
struct SwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 8)
            Capsule()
                .fill(configuration.isOn ? Theme.acc : Theme.line)
                .frame(width: 36, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(configuration.isOn ? Theme.onAcc : Theme.mute).padding(4)
                }
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
        }
        .opacity(enabled ? 1 : 0.45)
    }
}

extension ToggleStyle where Self == SwitchStyle {
    static var yellowSwitch: SwitchStyle { SwitchStyle() }
}

/// Zemin tonunda, ince kenarlı küçük kare: içinde ikon ya da kısa etiket (ör. dosya uzantısı).
struct Plate<Content: View>: View {
    var color: Color = Theme.plate
    var size: CGFloat = 28
    var foreground: Color = Theme.fg
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size >= 40 ? Mekit.radiusMedium : Mekit.radiusSmall)
        content
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(color, in: shape)
            .overlay(shape.strokeBorder(Theme.line))
    }
}

extension Plate where Content == AnyView {
    init(icon: String, color: Color = Theme.plate, size: CGFloat = 28, foreground: Color = Theme.fg) {
        self.init(color: color, size: size, foreground: foreground) {
            AnyView(Image(systemName: icon).font(.system(size: size * 0.46, weight: .medium)))
        }
    }

    /// Dosya uzantısını gösteren plaka.
    init(fileName: String, size: CGFloat = 28) {
        self.init(color: Theme.typeColor(fileName), size: size, foreground: Theme.mute) {
            AnyView(Text(verbatim: String((fileName as NSString).pathExtension.uppercased().prefix(4)))
                .font(Theme.mono(8, .medium)))
        }
    }
}

/// Bölüm başlığı: küçük Geist Mono, ikincil metin rengi.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.mono(12, .medium))
            .tracking(0.48) // label: 12px, 500, 0.04em
            .foregroundStyle(Theme.mute)
    }
}

/// Küçük etiket (ör. "Hazır", "5 öğe").
struct Chip: View {
    let text: String
    var background = Theme.tint
    var foreground = Theme.mute

    var body: some View {
        Text(text)
            .font(Theme.mono(11, .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(background, in: RoundedRectangle(cornerRadius: Mekit.radiusSmall))
    }
}

extension View {
    /// İnce kenarlıklı yüzey kartı.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Mekit.radiusLarge))
            .overlay(RoundedRectangle(cornerRadius: Mekit.radiusLarge).strokeBorder(Theme.line))
    }
}

/// Kart içindeki satırlar arasında, ikon hizasından başlayan ayırıcı.
struct RowDivider: View {
    var leading: CGFloat = 0

    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, leading)
    }
}

/// Mekit Lab işareti (takımyıldız). Kurala göre yalnızca Ayarlar › Hakkında bölümünde küçük imza olarak kullanılır.
/// `01 Logo/SVG/mekitlab-isaret-seffaf-*` ile aynı geometri (viewBox 6 5 52 54).
struct MekitMark: View {
    var height: CGFloat = 18
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { context, canvas in
            let s = canvas.height / 54
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 6) * s, y: (y - 5) * s) }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: (x - 6 - r) * s, y: (y - 5 - r) * s, width: 2 * r * s, height: 2 * r * s))
            }
            var line = Path()
            line.move(to: p(15, 47))
            [p(15, 17), p(32, 35), p(49, 17), p(49, 47)].forEach { line.addLine(to: $0) }
            context.stroke(line, with: .color(Mekit.color(Mekit.dim.value(dark: dark))),
                           style: StrokeStyle(lineWidth: max(0.75, 1.5 * s), lineCap: .round, lineJoin: .round))
            let star = Mekit.color(Mekit.text.value(dark: dark))
            for (x, y, r) in [(15.0, 47.0, 2.5), (15, 17, 3), (49, 17, 3), (49, 47, 2.5)] { context.fill(dot(x, y, r), with: .color(star)) }
            context.fill(dot(32, 35, 5), with: .color(Mekit.color(Mekit.spark.dark)))
            if !dark { context.stroke(dot(32, 35, 5), with: .color(Mekit.color(Mekit.sparkText.light)), lineWidth: 1.2 * s) }
            context.fill(dot(53, 54, 2), with: .color(Mekit.color(Mekit.clay.dark)))
            context.fill(dot(10, 9, 1.5), with: .color(Mekit.color(Mekit.lapis.dark)))
        }
        .frame(width: height * 52 / 54, height: height)
        .accessibilityLabel("Mekit Lab")
    }
}
