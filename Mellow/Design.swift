import AppKit
import SwiftUI
import ImageIO

extension Color {
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), radix: 16) ?? 0x83B5E5
        self.init(.sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, opacity: 1)
    }
}

func adaptive(_ light: String, _ dark: String) -> Color {
    func convert(_ hex: String) -> NSColor {
        let n = UInt32(hex, radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    let a = convert(light), b = convert(dark)
    return Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? b : a
    })
}

let ink = adaptive("202731", "F3F5FA")
let mutedInk = adaptive("65717F", "AAB5C4")
let milk = adaptive("FAFBFC", "171B22")
let softLine = adaptive("DFE4EA", "38414D")
let surfaceColor = adaptive("FFFFFF", "222831")
let secondarySurface = adaptive("F0F3F6", "2C343F")
let inverseInk = adaptive("FFFFFF", "171D25")

func reminderKindName(_ kind: ReminderKind) -> String {
    switch kind {
    case .water: return "喝水"
    case .eyes: return "休息眼睛"
    case .ticket: return "演唱会开票"
    case .takeout: return "点外卖"
    case .offWork: return "下班"
    case .outing: return "出门"
    case .custom: return "自定义"
    }
}

func drinkName(_ kind: DrinkKind) -> String {
    switch kind {
    case .water: return "水"
    case .coffee: return "咖啡"
    case .milk: return "牛奶"
    case .tea: return "茶"
    case .juice: return "果汁"
    case .other: return "其他"
    }
}

func drinkIcon(_ kind: DrinkKind) -> String {
    switch kind {
    case .water: return "drop"
    case .coffee: return "cup.and.saucer"
    case .milk: return "mug"
    case .tea: return "leaf"
    case .juice: return "carrot"
    case .other: return "waterbottle"
    }
}

func kindPastel(_ kind: ReminderKind) -> Color {
    switch kind {
    case .water: return adaptive("E9F2FA", "2D4255")
    case .eyes: return adaptive("EAF0DA", "3D4732")
    case .ticket: return adaptive("F6E4DF", "523D39")
    case .takeout: return adaptive("F5E9D7", "4F4334")
    case .offWork: return adaptive("F6E8DC", "4A3D35")
    case .outing: return adaptive("E8ECFA", "353D52")
    case .custom: return adaptive("F5EECF", "4D4837")
    }
}

private func stickerDirectory() throws -> URL {
    try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        .appendingPathComponent("Mellow/Stickers", isDirectory: true)
}

func importSticker(_ url: URL) throws -> String {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: 720
          ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
    let directory = try stickerDirectory()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let name = UUID().uuidString + ".png"
    let data = NSBitmapImageRep(cgImage: thumbnail).representation(using: .png, properties: [:])
    guard let data else { throw CocoaError(.fileReadCorruptFile) }
    try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    return "file:" + name
}

private let artCache = NSCache<NSString, NSImage>()

private func characterArt(kind: ReminderKind, sticker: String) -> NSImage? {
    let isFile = sticker.hasPrefix("file:")
    let key = isFile ? sticker : kind.rawValue
    if let cached = artCache.object(forKey: key as NSString) { return cached }
    let url: URL?
    if isFile {
        let name = String(sticker.dropFirst(5))
        guard name == (name as NSString).lastPathComponent else { return nil }
        url = try? stickerDirectory().appendingPathComponent(name)
    } else {
        url = Bundle.main.url(forResource: kind.rawValue, withExtension: "png")
    }
    guard let url, let image = NSImage(contentsOf: url) else { return nil }
    artCache.setObject(image, forKey: key as NSString)
    return image
}

struct Mascot: View {
    let kind: ReminderKind
    var sticker: String = "auto"
    var body: some View {
        if (sticker == "auto" || sticker.hasPrefix("file:")), let art = characterArt(kind: kind, sticker: sticker) {
            Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        } else {
            GeometryReader { geo in
                let symbol = [ReminderKind.water: "🥛", .eyes: "🌱", .ticket: "🎟️", .takeout: "🍱",
                              .offWork: "💼", .outing: "🎒", .custom: "🌟"]
                Text((sticker == "auto" || sticker.hasPrefix("file:")) ? (symbol[kind] ?? "🌟") : sticker)
                    .font(.system(size: min(geo.size.width, geo.size.height) * 0.77))
                    .minimumScaleFactor(0.4).lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }.accessibilityHidden(true)
        }
    }
}

struct BrandMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let rect = CGRect(x: 0, y: 0, width: s, height: s)
            ctx.fill(Path(roundedRect: rect, cornerRadius: s * 0.28), with: .linearGradient(
                Gradient(colors: [Color(hex: "90C8F3"), Color(hex: "4A86BE")]), startPoint: .zero, endPoint: CGPoint(x: s, y: s)))
            for i in 0..<4 {
                var petal = ctx
                petal.translateBy(x: s / 2, y: s / 2)
                petal.rotate(by: .degrees(Double(i) * 90 + 40))
                petal.fill(Path(roundedRect: CGRect(x: -s*0.11, y: -s*0.325, width: s*0.23, height: s*0.34), cornerRadius: s*0.112), with: .color(Color(hex: "FFFEEC")))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: s*0.45, y: s*0.45, width: s*0.10, height: s*0.10)), with: .color(Color(hex: "F2C679")))
        }
    }
}

struct Surface: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content.background(surfaceColor, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(softLine, lineWidth: 1))
    }
}

struct ActionPill: ButtonStyle {
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16).padding(.vertical, 10)
            .foregroundStyle(filled ? inverseInk : ink)
            .background(filled ? ink : surfaceColor, in: Capsule())
            .overlay(Capsule().strokeBorder(filled ? .clear : softLine))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

func timeText(_ date: Date) -> String {
    date.formatted(.dateTime.locale(Locale(identifier: "en_GB")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
}

func frequencyText(_ item: Reminder) -> String {
    switch item.cadence {
    case .interval:
        let n = item.intervalSeconds
        if n % 3600 == 0 { return "每 \(n / 3600) 小时" }
        if n % 60 == 0 { return "每 \(n / 60) 分钟" }
        return "每 \(n) 秒"
    case .daily: return "每天 " + timeText(item.scheduledAt)
    case .once:
        let comps = Calendar.current.dateComponents([.month, .day], from: item.scheduledAt)
        return "\(comps.month ?? 1)月\(comps.day ?? 1)日 " + timeText(item.scheduledAt)
    }
}

func cupMeasureText(_ milliliters: Int, size: Int) -> String {
    let cups = Double(milliliters) / Double(max(1, size))
    return cups.formatted(.number.precision(.fractionLength(0...3))) + " 杯"
}

func reminderWebURL(_ raw: String?) -> URL? {
    guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
          let parts = URLComponents(string: text),
          let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
          let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
    return parts.url
}

func reminderWhen(_ date: Date, relativeTo now: Date) -> String {
    if Calendar.current.isDate(date, inSameDayAs: now) { return timeText(date) }
    let day = date.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day())
    return day + " " + timeText(date)
}
