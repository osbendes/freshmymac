import CoreText
import Foundation
import SwiftUI

/// Mekit Lab ortak kimliği: renk değişkenleri ve yazı tipleri. Uygulama ve widget aynı kaynağı kullanır.
///
/// Değerler `Kurumsal Kimlik/03 Renkler ve Tipografi/mekitlab-renkler.css` ile birebir aynıdır;
/// başka yerde sabit hex yazılmaz. Rol kuralları: sarı (spark) ana eylemdir ve ekranda tektir,
/// kil ikincil vurgudur (bağlantılar, ikincil düğmeler, ilerleme). Açık temada sarı metin olarak
/// kullanılmaz, yerine `sparkText` (#7A6600) gelir.
enum Mekit {
    /// Koyu (varsayılan) ve açık tema değeri.
    struct Token: Sendable {
        let dark: Int
        let light: Int

        init(dark: Int, light: Int) { self.dark = dark; self.light = light }
        init(_ both: Int) { self.init(dark: both, light: both) }

        func value(dark isDark: Bool) -> Int { isDark ? dark : light }
    }

    static let bg = Token(dark: 0x0E1111, light: 0xF3EBDD)        // --bg
    static let surface = Token(dark: 0x121717, light: 0xFBF6EE)   // --surface
    static let line = Token(dark: 0x1F2826, light: 0xE2D6C3)      // --line
    static let text = Token(dark: 0xD8DEDB, light: 0x1A1F1E)      // --text
    static let muted = Token(dark: 0x8A9591, light: 0x5C6662)     // --muted
    static let dim = Token(dark: 0x6F7A76, light: 0x7A847F)       // --dim
    static let spark = Token(0xF1D207)                            // --spark
    static let sparkText = Token(dark: 0xF1D207, light: 0x7A6600) // --spark-text
    static let onSpark = Token(0x0E1111)                          // --on-spark
    static let clay = Token(0xE2683C)                             // --clay
    static let clayText = Token(dark: 0xEE8A63, light: 0xA8421D)  // --clay-text
    static let onClay = Token(0x0E1111)                           // --on-clay
    static let lapis = Token(0x3D5AFE)                            // --lapis (oyunlar; burada yalnızca logo noktası)
    static let focusRing = Token(dark: 0xF1D207, light: 0x2A3FD0) // --focus-ring

    /// --radius-sm / --radius-md / --radius-lg
    static let radiusSmall: CGFloat = 4
    static let radiusMedium: CGFloat = 8
    static let radiusLarge: CGFloat = 16

    static func color(_ hex: Int, opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255, opacity: opacity)
    }

    // MARK: Yazı tipleri

    /// Geist: başlık ve metin. Geist Mono: etiket, kod, dosya boyutu, zaman, alt bilgi.
    /// Geist yalnızca 400/500/600 ağırlıklarıyla gelir; daha kalın istekler 600'e iner.
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Geist-\(face(weight))", fixedSize: size)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .custom("GeistMono-\(face(weight))", fixedSize: size)
    }

    private static func face(_ weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight, .thin, .light, .regular: "Regular"
        case .medium: "Medium"
        default: "SemiBold"
        }
    }

    /// Paketteki `Fonts` klasöründeki yazı tiplerini bu süreç için etkinleştirir (uygulama ve widget ayrı süreçtir).
    /// `swift run` ile paket dışında çalışırken depo içindeki `Resources/Fonts` kullanılır.
    static func registerFonts() {
        guard !fontsRegistered else { return }
        fontsRegistered = true
        let candidates = [
            Bundle.main.resourceURL?.appending(path: "Fonts"),
            URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "Resources/Fonts"),
        ]
        guard let directory = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }),
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        for file in files where file.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }

    nonisolated(unsafe) private static var fontsRegistered = false
}

/// FreshMyMac'in kendi (ilk) logosu: sarı kare üzerinde parıltı. Arayüz Kuralları §2 gereği yeniden çizilmez;
/// Mekit dokunuşu olarak köşeye yalnızca küçük bir kil nokta eklenir.
struct AppMark: View {
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Mekit.color(Mekit.onSpark.dark))
            .frame(width: size, height: size)
            .background(Mekit.color(Mekit.spark.dark), in: RoundedRectangle(cornerRadius: size * 0.28))
            .overlay(alignment: .topTrailing) {
                Circle().fill(Mekit.color(Mekit.clay.dark))
                    .frame(width: max(4, size * 0.18), height: max(4, size * 0.18))
                    .offset(x: size * 0.06, y: -size * 0.06)
            }
            .accessibilityLabel("FreshMyMac")
    }
}
