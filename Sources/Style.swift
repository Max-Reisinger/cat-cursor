import AppKit
import simd

enum Animal: String, Codable, CaseIterable, Identifiable {
    case cat, fox, bunny, bear, dog, picture, tiger, lion, maltese, golden
    var id: String { rawValue }
    var label: String { L("animal.\(rawValue)") }
    static let selectable: [Animal] = [.cat, .tiger, .lion, .maltese, .golden]
    var word: String {
        switch self {
        case .cat: return "MEOW!"
        case .fox: return "YIP!"
        case .bunny: return "SQUEAK!"
        case .bear: return "ROAR!"
        case .dog: return "WOOF!"
        case .picture: return "HEY!"
        case .tiger: return "RAWR!"
        case .lion: return "ROAR!"
        case .maltese, .golden: return "WOOF!"
        }
    }
}

enum Pattern: Int, Codable, CaseIterable, Identifiable {
    case solid, tabby, tuxedo, patches, points, spots, suit, hood
    var id: Int { rawValue }
    var label: String { L("pattern.\(self)") }
}

enum Accessory: String, Codable, CaseIterable, Identifiable {
    case none, collar, bow, santa, cape
    var id: String { rawValue }
    var label: String { L("wear.\(rawValue)") }
}

/// Everything that makes one character look different from another. Colours are "RRGGBB".
struct Style: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = "Midnight"
    var animal = Animal.cat
    var pattern = Pattern.solid
    var fur = "0C0D11"
    var fur2 = "2A2A2A"
    var eye = "F9BE38"
    var pupil = "07080A"
    var pupilSize: Float = 0.72
    var eyeSize: Float = 1
    var outline = "FFFFFF"
    var outlineWidth: Float = 1
    var inner = "3C2A30"
    var nose = false
    var accent = "E5B437"
    var accessory = Accessory.none
    var accessoryColor = "D8392F"
    var chub: Float = 1
    var head: Float = 1
    var ears: Float = 1
    var tail: Float = 1
    var fluff: Float = 1
    var word = "MEOW!"
    var emoji = "🐸"
    var imageFile: String? = nil
    var hero: Power? = nil          // optional, so styles saved before heroes existed still open
    var power: Power { get { hero ?? .none } set { hero = newValue == .none ? nil : newValue } }

    static let builtins: [Style] = [
        Style(id: "midnight"),
        Style(id: "marmalade", name: "Marmalade", pattern: .tabby, fur: "F08C2E", fur2: "B9531A", eye: "FFFFFF", pupil: "1A1210", pupilSize: 0.84, inner: "F6B07A", nose: false),
        Style(id: "tuxedo", name: "Tuxedo", pattern: .tuxedo, fur: "17181C", fur2: "FBFAF6", eye: "8CCB5E", pupil: "0B0B0B", pupilSize: 0.7, outline: "D9DCE3", inner: "E9A7A7", nose: true, accessory: .bow),
        Style(id: "calico", name: "Calico", pattern: .patches, fur: "FBF5EA", fur2: "E58A3A", eye: "5B9E6B", pupil: "171310", pupilSize: 0.74, outline: "C9BBA6", inner: "F2B6AC", nose: true),
        Style(id: "siamese", name: "Siamese", pattern: .points, fur: "EFE2CC", fur2: "4A382F", eye: "6FB6E8", pupil: "14202B", pupilSize: 0.62, inner: "6B5145", nose: false),
        Style(id: "smoke", name: "Smoke", pattern: .tabby, fur: "8E97A3", fur2: "59626F", eye: "F2D24B", pupil: "15181C", pupilSize: 0.66, inner: "C8A3A6", nose: true, accessory: .collar, chub: 1.1),
        Style(id: "santa", name: "Santa Paws", accessory: .santa),
        // Heroes: fur2 is the suit, accessoryColor the cape and boots, accent the power.
        Style(id: "voltpaw", name: "Voltpaw", animal: .cat, pattern: .hood, fur: "FFD9A0", fur2: "4B2A9B", eye: "FFFFFF", pupil: "1B1036", pupilSize: 0.72, inner: "FFC83D", nose: true, accent: "27C4F5", accessory: .cape, accessoryColor: "FFC21F", word: "ZAP!", hero: .lightning),
        Style(id: "duskclaw", name: "Duskclaw", animal: .cat, pattern: .hood, fur: "8D8797", fur2: "1E1B2B", eye: "7CF0B4", pupil: "10131A", pupilSize: 0.5, inner: "4A3F6B", accent: "7A4FE0", accessory: .cape, accessoryColor: "5038B0", word: "POOF!", hero: .shadow),
        // Big cats: Tigers & Lions with species-specific behaviors and sounds.
        Style(id: "tiger", name: "Tiger", animal: .tiger, pattern: .tabby, fur: "F28D28", fur2: "1E1918", eye: "FFC840", pupil: "14100E", pupilSize: 0.70, inner: "E89B82", nose: true, accent: "F28D28", chub: 1.06, word: "RAWR!"),
        Style(id: "whitetiger", name: "White Tiger", animal: .tiger, pattern: .tabby, fur: "F4F2EE", fur2: "25272E", eye: "68C7F0", pupil: "101620", pupilSize: 0.68, outline: "DCE2EC", inner: "EFA8AC", nose: true, accent: "68C7F0", chub: 1.06, word: "RAWR!"),
        Style(id: "lion", name: "Lion", animal: .lion, pattern: .solid, fur: "F0B856", fur2: "8D4A1F", eye: "F7B733", pupil: "19120D", pupilSize: 0.70, inner: "E6A77C", nose: true, accent: "E5A82E", chub: 1.05, word: "ROAR!"),
        Style(id: "whitelion", name: "White Lion", animal: .lion, pattern: .solid, fur: "F6EFE2", fur2: "C89B54", eye: "E8AE38", pupil: "1B1510", pupilSize: 0.68, outline: "E5DEC9", inner: "EAB49A", nose: true, accent: "D9A542", chub: 1.05, word: "ROAR!"),
        // Line Puppies: Maltese & Golden Retriever comic duo!
        Style(id: "maltese", name: "Line Puppy", animal: .maltese, pattern: .solid, fur: "FFFFFF", fur2: "1B1919", eye: "1B1919", pupil: "1B1919", pupilSize: 0.72, outline: "FFFFFF", inner: "FF9FB0", nose: true, accent: "FA5C75", chub: 1.05, word: "WOOF!"),
        Style(id: "golden", name: "Golden Puppy", animal: .golden, pattern: .solid, fur: "D9C2A3", fur2: "1B1919", eye: "1B1919", pupil: "1B1919", pupilSize: 0.72, outline: "FFFFFF", inner: "F6968D", nose: true, accent: "FA5C75", accessory: .collar, accessoryColor: "E86458", chub: 1.06, word: "WOOF!"),
    ]
    /// What people read. A style is saved with its English words, and words somebody typed are never translated.
    var title: String { let b = Style.builtins.first { $0.id == id }; return b?.name == name ? L("style.\(id)") : name }
    var says: String { Style.words[word].map { L("word.\($0)") } ?? word }
    private static let words = ["MEOW!": "meow", "YIP!": "yip", "SQUEAK!": "squeak", "ROAR!": "roar", "RAWR!": "rawr", "WOOF!": "woof", "HEY!": "hey", "RIBBIT!": "ribbit", "ZAP!": "zap", "FWOOSH!": "fwoosh", "BRRR!": "brrr", "BOOM!": "boom", "POOF!": "poof", "TA-DA!": "tada"]
    var isBuiltin: Bool { Style.builtins.contains { $0.id == id } }

    static func random() -> Style {
        func hex(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> String { NSColor(hue: h.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1).hex }
        var s = Style()
        s.id = UUID().uuidString
        s.name = L("surprise.names").split { ",，、".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.randomElement() ?? "Biscuit"
        s.animal = [Animal.cat, .cat, .tiger, .lion, .maltese, .golden].randomElement()!
        s.word = s.animal.word
        s.pattern = s.animal == .tiger ? .tabby : ((s.animal == .lion || s.animal == .maltese || s.animal == .golden) ? .solid : Pattern.allCases.filter { $0.rawValue < 6 }.randomElement()!)
        let h = CGFloat.random(in: 0...1), dark = Bool.random()
        s.fur = hex(h, .random(in: 0.15...0.7), dark ? .random(in: 0.1...0.35) : .random(in: 0.75...1))
        s.fur2 = hex(h + .random(in: -0.08...0.08), .random(in: 0.2...0.7), dark ? .random(in: 0.6...1) : .random(in: 0.3...0.6))
        s.eye = hex(h + 0.5, 0.65, 0.95)
        s.pupil = "101010"
        s.pupilSize = .random(in: 0.6...0.85)
        s.inner = hex(0.98, 0.3, 0.92)
        s.nose = Bool.random()
        s.accent = s.eye
        s.accessory = Accessory.allCases.randomElement()!
        s.accessoryColor = hex(h + 0.35, 0.75, 0.85)
        s.chub = .random(in: 0.88...1.22); s.head = .random(in: 0.9...1.15)
        s.ears = .random(in: 0.8...1.25); s.tail = .random(in: 0.7...1.2)
        s.fluff = .random(in: 0.9...1.9)
        return s
    }
}

extension NSColor {
    convenience init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hex: String {
        guard let c = usingColorSpace(.sRGB) else { return "000000" }
        let f = { (x: CGFloat) in Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", f(c.redComponent), f(c.greenComponent), f(c.blueComponent))
    }
    var rgba: SIMD4<Float> {
        let c = usingColorSpace(.sRGB) ?? .black
        return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1)
    }
}
