// Kur'an'da ki Mesaj — iOS ana ekran widget'ları (WidgetKit).
// Tek dosya: Xcode'da Widget Extension target'ına eklemesi kolay olsun diye
// bundle + iki widget + tema birlikte. Veriyi Flutter home_widget'ın yazdığı
// App Group UserDefaults'tan okur (group.com.kurandakimesaj.app).
//
// Domain kuralı #2: Ayet widget'ında Arapça hat YOK — Amiri Quran fontu bu
// extension'a paketli olmadığından yalnızca Türkçe meal + kaynak gösterilir.

import WidgetKit
import SwiftUI

private let appGroup = "group.com.kurandakimesaj.app"

// ── Tema — Android widget'larıyla (res/layout/*_widget.xml) aynı kart ──────
private extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

private let gold = Color(hex: 0xD9B26A)
private let hijriColor = Color(hex: 0xDDE7E1)
private let labelColor = Color(hex: 0xA9C2B5)

private extension View {
    // Kart + sahne arka plana konur: iOS 17'de containerBackground kenar
    // boşluklarından etkilenmez (sahne köşeye dayanır), içerik sistem
    // boşluğunu alır. Eski sürümlerde boşluğu kendimiz veririz.
    @ViewBuilder func cardBackground<B: View>(_ bg: B) -> some View {
        let content = self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { bg }
        } else {
            content.padding().background(bg)
        }
    }
}

/// Android vektörleriyle aynı 200×120 koordinat düzleminde çizilen yol.
private struct ScenePath: Shape {
    let draw: (inout Path) -> Void
    func path(in rect: CGRect) -> Path {
        var p = Path()
        draw(&p)
        return p.applying(CGAffineTransform(scaleX: rect.width / 200, y: rect.height / 120))
    }
}

private func curveTo(_ p: inout Path, _ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat,
                     _ c2y: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y),
               control2: CGPoint(x: c2x, y: c2y))
}

/// Sağ alt sahne: hilal + cami silueti + zümrüt dalga (widget_mosque_scene.xml).
private struct MosqueScene: View {
    var body: some View {
        ZStack {
            ScenePath { $0.addEllipse(in: CGRect(x: 125, y: 13, width: 30, height: 30)) }
                .fill(Color(hex: 0xF2E3B3, alpha: 0.07))
            ZStack {
                ScenePath { $0.addEllipse(in: CGRect(x: 130, y: 18, width: 20, height: 20)) }
                    .fill(Color(hex: 0xF2E3B3))
                ScenePath { $0.addEllipse(in: CGRect(x: 137, y: 14, width: 16, height: 16)) }
                    .fill(Color.black).blendMode(.destinationOut)
            }
            .compositingGroup()
            ScenePath { p in // minare
                p.move(to: CGPoint(x: 170, y: 26))
                p.addLine(to: CGPoint(x: 173, y: 12))
                p.addLine(to: CGPoint(x: 176, y: 26))
                p.closeSubpath()
                p.addRect(CGRect(x: 168, y: 26, width: 10, height: 4))
                p.addRect(CGRect(x: 169, y: 30, width: 8, height: 24))
                p.addRect(CGRect(x: 166, y: 54, width: 14, height: 3))
                p.addRect(CGRect(x: 168, y: 57, width: 10, height: 51))
            }
            .fill(Color(hex: 0x123326))
            ScenePath { p in // ana kubbe + alem + yan kubbeler
                p.addRect(CGRect(x: 118, y: 52, width: 2, height: 8))
                p.move(to: CGPoint(x: 96, y: 84))
                curveTo(&p, 96, 70, 106, 60, 119, 60)
                curveTo(&p, 132, 60, 142, 70, 142, 84)
                p.closeSubpath()
                p.move(to: CGPoint(x: 74, y: 94))
                curveTo(&p, 74, 87, 79, 82, 85, 82)
                curveTo(&p, 91, 82, 96, 87, 96, 94)
                p.closeSubpath()
                p.addRect(CGRect(x: 72, y: 94, width: 26, height: 14))
                p.move(to: CGPoint(x: 146, y: 92))
                curveTo(&p, 146, 86, 150, 82, 155, 82)
                curveTo(&p, 160, 82, 164, 86, 164, 92)
                p.closeSubpath()
                p.addRect(CGRect(x: 144, y: 92, width: 22, height: 16))
            }
            .fill(Color(hex: 0x143A2B))
            ScenePath { $0.addRect(CGRect(x: 90, y: 84, width: 58, height: 24)) }
                .fill(Color(hex: 0x112F23))
            ScenePath { p in // kemerli pencereler
                for x: CGFloat in [101, 117, 133] {
                    p.addRect(CGRect(x: x, y: 95, width: 4, height: 5))
                    p.addEllipse(in: CGRect(x: x, y: 93, width: 4, height: 4))
                }
            }
            .fill(Color(hex: 0xD9B26A, alpha: 0.18))
            ScenePath { p in // zümrüt dalga
                p.move(to: CGPoint(x: 50, y: 120))
                curveTo(&p, 90, 117, 125, 108, 155, 98)
                curveTo(&p, 175, 91, 189, 84, 200, 78)
                p.addLine(to: CGPoint(x: 200, y: 120))
                p.closeSubpath()
            }
            .fill(LinearGradient(
                gradient: Gradient(colors: [Color(hex: 0x0D2A1F), Color(hex: 0x2F7D4F)]),
                startPoint: UnitPoint(x: 0.25, y: 1), endPoint: UnitPoint(x: 1, y: 0.67)))
            ScenePath { p in
                p.move(to: CGPoint(x: 56, y: 119))
                curveTo(&p, 95, 115, 128, 106, 157, 95)
                curveTo(&p, 177, 88, 190, 81, 200, 74)
            }
            .stroke(Color(hex: 0x5FB27F, alpha: 0.7), lineWidth: 1.2)
        }
        .aspectRatio(200.0 / 120.0, contentMode: .fit)
    }
}

/// Buzlu cam hissi veren zümrüt degrade + sağ altta sahne.
private struct CardBackground: View {
    var sceneHeight: CGFloat
    var sceneOpacity: Double = 1
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(gradient: Gradient(colors: [Color(hex: 0x1B4434), Color(hex: 0x0A1F18)]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            MosqueScene().frame(height: sceneHeight).opacity(sceneOpacity)
        }
    }
}

/// Başlık: logo + ad | takvim + hicri tarih, altında etiket.
private struct CardHeader: View {
    let hijri: String
    let label: String
    var showBrand = true
    var body: some View {
        HStack(spacing: 0) {
            if showBrand {
                Image("WidgetLogo").resizable().frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text("Kur'an'da ki Mesaj").font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.leading, 8)
                Spacer(minLength: 0)
                Rectangle().fill(Color.white.opacity(0.2)).frame(width: 1, height: 30)
                    .padding(.horizontal, 10)
            }
            VStack(alignment: .leading, spacing: 2) {
                if !hijri.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar").font(.system(size: 11))
                        Text(hijri).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundColor(hijriColor)
                }
                Text(label).font(.system(size: 9)).tracking(1.4).foregroundColor(labelColor)
                    .lineLimit(1)
            }
        }
    }
}

/// çizgi – rozet – çizgi süsü (widget_ornament.xml).
private struct Ornament: View {
    var body: some View {
        HStack(spacing: 4) {
            Rectangle().frame(width: 48, height: 1)
            Image(systemName: "seal").font(.system(size: 10))
            Rectangle().frame(width: 48, height: 1)
        }
        .foregroundColor(Color.white.opacity(0.75))
        .accessibilityHidden(true)
    }
}

// ── Kilit ekranı (iOS 16+ accessory aileleri) ───────────────────────────────
// Sade: kart/renk yok, sistem kilit ekranı tonlamasını uygular.
private extension WidgetFamily {
    var isAccessory: Bool {
        if #available(iOS 16.0, *) {
            return self == .accessoryInline || self == .accessoryRectangular
                || self == .accessoryCircular
        }
        return false
    }
}

private extension View {
    @ViewBuilder func lockBackground() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(.clear, for: .widget)
        } else {
            self
        }
    }
}

private func defaults() -> UserDefaults? { UserDefaults(suiteName: appGroup) }

// ── Ezan saati widget'ı ────────────────────────────────────────────────────
struct PrayerEntry: TimelineEntry {
    let date: Date
    let hijri: String
    let nextName: String
    let nextTime: String
    let location: String
}

struct PrayerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PrayerEntry {
        PrayerEntry(date: Date(), hijri: "", nextName: "—", nextTime: "--:--", location: "")
    }
    func getSnapshot(in context: Context, completion: @escaping (PrayerEntry) -> Void) {
        completion(read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<PrayerEntry>) -> Void) {
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [read()], policy: .after(next)))
    }
    private func read() -> PrayerEntry {
        let d = defaults()
        return PrayerEntry(
            date: Date(),
            hijri: d?.string(forKey: "hijri_date") ?? "",
            nextName: d?.string(forKey: "prayer_next_name") ?? "—",
            nextTime: d?.string(forKey: "prayer_next_time") ?? "--:--",
            location: d?.string(forKey: "prayer_location") ?? ""
        )
    }
}

@available(iOS 16.0, *)
struct PrayerLockView: View {
    var entry: PrayerEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text("\(entry.nextName) \(entry.nextTime)")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(entry.nextName).font(.system(size: 10)).lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(entry.nextTime).font(.system(size: 15, weight: .semibold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(4)
                }
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Text("SIRADAKİ VAKİT").font(.system(size: 10)).tracking(1).opacity(0.7)
                    Text("\(entry.nextName) \(entry.nextTime)").font(.headline)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if !entry.location.isEmpty {
                        Text(entry.location).font(.caption2).opacity(0.7).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .widgetURL(URL(string: "homeWidget://prayer"))
        .lockBackground()
    }
}

struct PrayerWidgetView: View {
    var entry: PrayerEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if #available(iOS 16.0, *) {
            if family.isAccessory { PrayerLockView(entry: entry) } else { home }
        } else {
            home
        }
    }
    private var home: some View {
        let small = family == .systemSmall
        // Sabit punto + minimumScaleFactor: büyük Dynamic Type'ta saat kesilmez, küçülür.
        return VStack(alignment: .leading, spacing: 0) {
            CardHeader(hijri: entry.hijri, label: "SIRADAKİ VAKİT", showBrand: !small)
            Text(entry.nextName).font(.system(size: small ? 20 : 24, weight: .light))
                .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.top, 6)
            Text(entry.nextTime).font(.system(size: small ? 40 : 54, weight: .medium))
                .monospacedDigit().foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 0)
            Ornament()
        }
        .widgetURL(URL(string: "homeWidget://prayer"))
        .cardBackground(CardBackground(sceneHeight: small ? 60 : 110))
    }
}

struct PrayerWidget: Widget {
    let kind = "PrayerWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PrayerProvider()) { entry in
            PrayerWidgetView(entry: entry)
        }
        .configurationDisplayName("Ezan Saati")
        .description("Sıradaki namaz vakti ve hicri tarih.")
        .supportedFamilies(prayerFamilies)
    }
}

// ── Günün ayeti widget'ı ───────────────────────────────────────────────────
struct AyahEntry: TimelineEntry {
    let date: Date
    let hijri: String
    let meal: String
    let ref: String
}

struct AyahProvider: TimelineProvider {
    func placeholder(in context: Context) -> AyahEntry {
        AyahEntry(date: Date(), hijri: "", meal: "", ref: "")
    }
    func getSnapshot(in context: Context, completion: @escaping (AyahEntry) -> Void) {
        completion(read())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<AyahEntry>) -> Void) {
        // Günde bir değişir; bir sonraki gün başında yenile.
        let tomorrow = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        completion(Timeline(entries: [read()], policy: .after(tomorrow)))
    }
    private func read() -> AyahEntry {
        let d = defaults()
        return AyahEntry(
            date: Date(),
            hijri: d?.string(forKey: "hijri_date") ?? "",
            meal: d?.string(forKey: "ayah_meal") ?? "",
            ref: d?.string(forKey: "ayah_ref") ?? ""
        )
    }
}

@available(iOS 16.0, *)
struct AyahLockView: View {
    var entry: AyahEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.meal.isEmpty ? "Uygulamayı açınca günün ayeti gelir." : entry.meal)
                .font(.caption).lineLimit(3)
            if !entry.ref.isEmpty {
                Text(entry.ref).font(.caption2).bold().opacity(0.7).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "homeWidget://ayah"))
        .lockBackground()
    }
}

struct AyahWidgetView: View {
    var entry: AyahEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if #available(iOS 16.0, *) {
            if family.isAccessory { AyahLockView(entry: entry) } else { home }
        } else {
            home
        }
    }
    private var home: some View {
        let large = family == .systemLarge
        return VStack(alignment: .leading, spacing: 0) {
            CardHeader(hijri: entry.hijri, label: "GÜNÜN AYETİ")
            Text(entry.meal.isEmpty ? "Uygulamayı açınca günün ayeti gelir." : entry.meal)
                .font(.system(size: large ? 17 : 14, weight: .light)).foregroundColor(.white)
                .lineSpacing(2).lineLimit(large ? 9 : 3)
                .padding(.top, 8)
            Spacer(minLength: 0)
            if !entry.ref.isEmpty {
                Text(entry.ref).font(.system(size: 12, weight: .medium)).foregroundColor(gold)
                    .lineLimit(1).padding(.bottom, 3)
            }
            Ornament()
        }
        .widgetURL(URL(string: "homeWidget://ayah"))
        // Sahne meal altına binmesin diye küçük ve soluk (Android ile aynı).
        .cardBackground(CardBackground(sceneHeight: 72, sceneOpacity: 0.55))
    }
}

struct AyahWidget: Widget {
    let kind = "AyahWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AyahProvider()) { entry in
            AyahWidgetView(entry: entry)
        }
        .configurationDisplayName("Günün Ayeti")
        .description("Günün ayetinin meali.")
        .supportedFamilies(ayahFamilies)
    }
}

// Kilit ekranı aileleri yalnız iOS 16+ (deployment target 14).
private var prayerFamilies: [WidgetFamily] {
    if #available(iOS 16.0, *) {
        return [.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular, .accessoryCircular]
    }
    return [.systemSmall, .systemMedium]
}

private var ayahFamilies: [WidgetFamily] {
    if #available(iOS 16.0, *) {
        return [.systemMedium, .systemLarge, .accessoryRectangular]
    }
    return [.systemMedium, .systemLarge]
}

// ── Bundle ─────────────────────────────────────────────────────────────────
@main
struct KuranWidgetBundle: WidgetBundle {
    var body: some Widget {
        PrayerWidget()
        AyahWidget()
    }
}
