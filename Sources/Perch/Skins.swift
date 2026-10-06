import SwiftUI

/// Island skins. Apple's Dynamic Island is black because it has to merge with the camera, so a
/// skin is a black island *wearing* its world: near-black where it meets the notch, deepening to
/// the skin's tone below, a rim in the skin's metal, a signature hairline that shows even on the
/// 32 pt resting island, and, once the island opens, its motif and a faint emblem.
///
/// Inspired by heroes, wizarding houses and great houses, but every name, emblem and motif is our
/// own drawing: no franchise names, logos, emblems or sigils (a test guards the names).
struct Skin: Identifiable, Equatable {
    enum Collection: String, CaseIterable, Identifiable {
        case perch = "Perch", heroes = "Heroes", wizarding = "Wizarding", houses = "Great Houses", anime = "Anime", stage = "Stage"
        var id: String { rawValue }
    }

    /// The world's signature, drawn along the island's lower edge when it opens.
    enum Motif: Equatable {
        case scarf(Color, Color)   // the two-colour school scarf
        case engraved              // an engraved metal border, as on armour or a hall's lintel
        case web                   // threads radiating from a corner
        case noirCity              // rain, a gothic skyline, a searchlight
        case cape                  // a red cape sweeping down one side, a sunrise
        case armour                // panel seams and a reactor glow
        case storm                 // cloud and lightning
        case signature             // Perch's own: a quiet sheen and a glow under the camera
        case gems                  // six gems set in a gold band
        case swirl                 // a spiral mark and a running stripe
        case ichimatsu(Color, Color) // the traditional checked weave
        case aura                  // flame tongues of energy rising from the edge
        case hud                   // a cockpit's corner brackets and warning stripes
        case stage                 // stage beams and a sea of light-sticks
    }

    enum Pattern { case web, gothic, rays, hexes, lightning, sparkles, frost, embers, waves, petals, scales, crowns, feathers, plain }

    let id: String
    let name: String
    let collection: Collection
    /// The body's tone at its lower edge; deep enough that white text keeps 4.5:1.
    let deep: Color
    /// The rim and engraving metal, light to dark.
    let metal: [Color]
    /// Toggles and highlights on the island.
    let accent: Color
    let motif: Motif
    /// A fine texture in the motif band (.plain for none).
    let texture: Pattern
    let emblem: Emblem?

    var rim: Color { metal[min(1, metal.count - 1)] }
    var top: Color { Color(hex: "#060607").mixed(with: deep, 0.25) }
    var bottom: Color { deep }
    var pattern: Pattern { texture }
    /// A fallback glyph for places that need a symbol (the menu bar).
    var symbol: String {
        switch emblem {
        case .lion: return "crown.fill"
        case .wolf, .badger: return "pawprint.fill"
        case .serpent: return "drop.fill"
        case .eagle, .falcon, .owl, .raven: return "bird.fill"
        case .dragon: return "flame.fill"
        case .stag: return "leaf.fill"
        case .kraken, .trout: return "water.waves"
        case .rose: return "camera.macro"
        case .sunSpear: return "sun.max.fill"
        case .searchlight: return "light.beacon.max.fill"
        case .perchMark: return "capsule.fill"
        case .shuriken: return "star.fill"
        case .blossom: return "camera.macro"
        case nil:
            switch motif {
            case .web: return "network"
            case .cape: return "sun.horizon.fill"
            case .armour: return "circle.circle.fill"
            case .storm: return "bolt.fill"
            case .gems: return "suit.diamond.fill"
            case .aura: return "flame.fill"
            case .hud: return "hexagon.fill"
            case .stage: return "music.mic"
            default: return "sparkles"
            }
        }
    }

    static func find(_ id: String) -> Skin? { all.first { $0.id == id } }

    /// The skin that's on, if any.
    static var current: Skin? { find(Preferences.shared.skinID) }

    /// The colours widgets draw their figures in, or nil for Perch's own colours. The official
    /// Perch skin keeps them: it's the app as designed, only dressed.
    static var widgetPalette: [Color]? {
        guard let skin = current, skin.collection != .perch else { return nil }
        return skin.dataPalette
    }

    /// The skin a fresh install wears.
    static let defaultID = "perch"

    /// Three data colours for widgets (rings, charts, figures): bright on the skin's dark body
    /// and drawn from its world. Status colours (normal, warning, critical) never come from here.
    var palette: [Color] {
        func c(_ h: String) -> Color { Color(hex: h) }
        switch id {
        case "web-slinger": return [c("#FF4655"), c("#4C7DFF"), c("#F2F2F2")]
        case "night-guardian": return [c("#F5C518"), c("#9AA3B2"), c("#E8E8E8")]
        case "sky-hero": return [c("#FF7378"), c("#FFD43B"), c("#8AB8FF")]
        case "iron-core": return [c("#63E6FF"), c("#F2B533"), c("#FF5A5F")]
        case "thunder-god": return [c("#9FD3FF"), c("#D0D8E4"), c("#FF5C4D")]
        case "lions-courage": return [c("#F2C14E"), c("#FF5A5F"), c("#FFE9C2")]
        case "serpents-cunning": return [c("#3DDC97"), c("#C9D1D9"), c("#8BE0B8")]
        case "eagles-wit": return [c("#5B8CFF"), c("#D29A5A"), c("#A9C1FF")]
        case "badgers-loyalty": return [c("#F0C419"), c("#FFE38A"), c("#C9C9C9")]
        case "frost-wolf": return [c("#B8D4E8"), c("#E8F1F7"), c("#7FA6C4")]
        case "golden-lion": return [c("#F3C14B"), c("#FF5A5F"), c("#FFE9A8")]
        case "dragonfire": return [c("#FF5A36"), c("#FFC53D"), c("#C9C9C9")]
        case "storm-stag": return [c("#F4D03F"), c("#FFF1A8"), c("#B7B7B7")]
        case "kraken-tide": return [c("#D4AF37"), c("#3FB8B0"), c("#9FE3D9")]
        case "rose-garden": return [c("#E6C35C"), c("#5FCB7A"), c("#FF7A9C")]
        case "desert-sun": return [c("#FFB03B"), c("#FF6A3D"), c("#FFE0A0")]
        case "river-trout": return [c("#FF8A94"), c("#8FB2FF"), c("#C9D1D9")]
        case "sky-falcon": return [c("#9CC3F0"), c("#EAF2FB"), c("#6FA4DE")]
        case "perch": return [c("#4C9BFF"), c("#64D2FF"), c("#FF6482")]
        case "six-gems": return [c("#C58BFF"), c("#FFD43B"), c("#5BE38A")]
        case "shadow-runner": return [c("#FF9A3D"), c("#FFD08A"), c("#6FB8FF")]
        case "sakura-blade": return [c("#7FE3C0"), c("#FFB3CB"), c("#E6E6E6")]
        case "ki-surge": return [c("#FFD84A"), c("#FF8A3D"), c("#8AB8FF")]
        case "mecha-pilot": return [c("#9CFF6E"), c("#C9A2FF"), c("#FF9A3D")]
        case "purple-stage": return [c("#C9A2FF"), c("#FF8AD8"), c("#8AE0FF")]
        default: return [accent, metal[0], rim]
        }
    }

    /// Whether the island is drawn light right now (Appearance › Light, or System in light mode).
    static var islandIsLight: Bool {
        switch Preferences.shared.theme {
        case .light: return true
        case .dark: return false
        case .system: return NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        }
    }

    /// The palette for the island as it's drawn: on a light island, deep versions of the same
    /// hues, so figures keep 4.5:1 against the pale body (UI UX Pro Max `color-dark-mode`).
    var dataPalette: [Color] { Skin.islandIsLight ? palette.map { $0.mixed(with: .black, 0.7) } : palette }

    /// Lettering in the world's voice: a serif for the houses' heraldry, a wide face for the
    /// heroes, Perch's SF Rounded for Perch and the anime worlds, plain SF for the stage.
    var fontDesign: Font.Design {
        switch collection {
        case .heroes, .stage: return .default
        case .perch, .anime: return .rounded
        case .wizarding, .houses: return .serif
        }
    }
    var fontWidth: Font.Width { collection == .heroes ? .expanded : .standard }

    /// The body's gradient: near-black at the notch, the skin's tone below. Light appearance gets a
    /// pale version so the island's dark text stays readable.
    func gradient(_ scheme: ColorScheme) -> LinearGradient {
        let colors = scheme == .dark ? [top, deep] : [deep.mixed(with: .white, 0.9), deep.mixed(with: .white, 0.8)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private static func c(_ hex: String) -> Color { Color(hex: hex) }
    static let goldMetal = [c("#FFE9A8"), c("#E2B04A"), c("#9A6A1C")]
    static let silverMetal = [c("#FFFFFF"), c("#C9D1D9"), c("#7D8894")]
    static let bronzeMetal = [c("#F6D2A8"), c("#C08A4E"), c("#6E4524")]

    static let all: [Skin] = [
        // Perch: the official look. Graphite that still reads as Apple's black island, a silver
        // rim, and the Perch mark.
        Skin(id: "perch", name: "Perch", collection: .perch, deep: c("#16181D"),
             metal: silverMetal, accent: c("#0A84FF"), motif: .signature, texture: .plain, emblem: .perchMark),

        // Heroes
        Skin(id: "web-slinger", name: "Web Slinger", collection: .heroes, deep: c("#3A0A12"),
             metal: [c("#FF8A92"), c("#E0303E"), c("#7A0A12")], accent: c("#FF3B48"), motif: .web, texture: .plain, emblem: nil),
        Skin(id: "night-guardian", name: "Night Guardian", collection: .heroes, deep: c("#14161B"),
             metal: [c("#FFE9A0"), c("#D9A91A"), c("#7A5A08")], accent: c("#F5C518"), motif: .noirCity, texture: .plain, emblem: nil),
        Skin(id: "sky-hero", name: "Sky Hero", collection: .heroes, deep: c("#0C1E57"),
             metal: [c("#FFF1A8"), c("#F2C230"), c("#9C7408")], accent: c("#E8262E"), motif: .cape, texture: .plain, emblem: nil),
        Skin(id: "iron-core", name: "Iron Core", collection: .heroes, deep: c("#320709"),
             metal: goldMetal, accent: c("#63E6FF"), motif: .armour, texture: .plain, emblem: nil),
        Skin(id: "thunder-god", name: "Thunder God", collection: .heroes, deep: c("#161D2B"),
             metal: silverMetal, accent: c("#9FD3FF"), motif: .storm, texture: .plain, emblem: nil),
        Skin(id: "six-gems", name: "Six Gems", collection: .heroes, deep: c("#22103A"),
             metal: goldMetal, accent: c("#B65CFF"), motif: .gems, texture: .plain, emblem: nil),

        // Wizarding: the four houses' colours and animals
        Skin(id: "lions-courage", name: "Lion's Courage", collection: .wizarding, deep: c("#3E070C"),
             metal: goldMetal, accent: c("#E8B34B"), motif: .scarf(c("#8A0E18"), c("#E2B04A")), texture: .plain, emblem: .lion),
        Skin(id: "serpents-cunning", name: "Serpent's Cunning", collection: .wizarding, deep: c("#082D1E"),
             metal: silverMetal, accent: c("#9FD4BC"), motif: .scarf(c("#0F5A3A"), c("#C3CBD2")), texture: .plain, emblem: .serpent),
        Skin(id: "eagles-wit", name: "Eagle's Wit", collection: .wizarding, deep: c("#0E1B42"),
             metal: bronzeMetal, accent: c("#D29A5A"), motif: .scarf(c("#1E3576"), c("#B07A47")), texture: .plain, emblem: .eagle),
        Skin(id: "badgers-loyalty", name: "Badger's Loyalty", collection: .wizarding, deep: c("#2A2209"),
             metal: goldMetal, accent: c("#F0C419"), motif: .scarf(c("#111111"), c("#F0C419")), texture: .plain, emblem: .badger),

        // Great Houses: colours and creatures, our own crests
        Skin(id: "frost-wolf", name: "Frost Wolf", collection: .houses, deep: c("#1D242C"),
             metal: silverMetal, accent: c("#B8D4E8"), motif: .engraved, texture: .frost, emblem: .wolf),
        Skin(id: "golden-lion", name: "Golden Lion", collection: .houses, deep: c("#3A080C"),
             metal: goldMetal, accent: c("#F3C14B"), motif: .engraved, texture: .plain, emblem: .lion),
        Skin(id: "dragonfire", name: "Dragonfire", collection: .houses, deep: c("#1C0706"),
             metal: [c("#FFB07A"), c("#D2391E"), c("#5A0F08")], accent: c("#FF5A36"), motif: .engraved, texture: .embers, emblem: .dragon),
        Skin(id: "storm-stag", name: "Storm Stag", collection: .houses, deep: c("#272007"),
             metal: goldMetal, accent: c("#F4D03F"), motif: .engraved, texture: .plain, emblem: .stag),
        Skin(id: "kraken-tide", name: "Kraken Tide", collection: .houses, deep: c("#0A2224"),
             metal: [c("#F0D888"), c("#B8962E"), c("#5A4612")], accent: c("#D4AF37"), motif: .engraved, texture: .waves, emblem: .kraken),
        Skin(id: "rose-garden", name: "Rose Garden", collection: .houses, deep: c("#0E2A16"),
             metal: goldMetal, accent: c("#E6C35C"), motif: .engraved, texture: .petals, emblem: .rose),
        Skin(id: "desert-sun", name: "Desert Sun", collection: .houses, deep: c("#3A1407"),
             metal: [c("#FFE0A0"), c("#E8862E"), c("#7A3410")], accent: c("#FFB03B"), motif: .engraved, texture: .plain, emblem: .sunSpear),
        Skin(id: "river-trout", name: "River Trout", collection: .houses, deep: c("#13244A"),
             metal: silverMetal, accent: c("#E05563"), motif: .engraved, texture: .waves, emblem: .trout),
        Skin(id: "sky-falcon", name: "Sky Falcon", collection: .houses, deep: c("#152C4F"),
             metal: silverMetal, accent: c("#9CC3F0"), motif: .engraved, texture: .feathers, emblem: .falcon),

        // Anime: original worlds in the genre's spirit, no characters
        Skin(id: "shadow-runner", name: "Shadow Runner", collection: .anime, deep: c("#2A1206"),
             metal: [c("#FFD0A0"), c("#FF8A1F"), c("#8A3A08")], accent: c("#FF8A1F"), motif: .swirl, texture: .plain, emblem: .shuriken),
        Skin(id: "sakura-blade", name: "Sakura Blade", collection: .anime, deep: c("#0B2620"),
             metal: [c("#FFE1EA"), c("#E58FAE"), c("#7A3A50")], accent: c("#7FE3C0"),
             motif: .ichimatsu(c("#1F7A55"), c("#0B0B0B")), texture: .plain, emblem: .blossom),
        Skin(id: "ki-surge", name: "Ki Surge", collection: .anime, deep: c("#1A1640"),
             metal: [c("#FFF1A8"), c("#FFB21F"), c("#9C5A08")], accent: c("#FFD84A"), motif: .aura, texture: .plain, emblem: nil),
        Skin(id: "mecha-pilot", name: "Mecha Pilot", collection: .anime, deep: c("#1F1036"),
             metal: [c("#D8FFC2"), c("#7CE34A"), c("#2F6A14")], accent: c("#9CFF6E"), motif: .hud, texture: .hexes, emblem: nil),

        // Stage: a concert's light, no performers
        Skin(id: "purple-stage", name: "Purple Stage", collection: .stage, deep: c("#26103F"),
             metal: [c("#F0E0FF"), c("#B57BFF"), c("#5A2A8A")], accent: c("#B57BFF"), motif: .stage, texture: .plain, emblem: nil),
    ]
}

/// The skin's quiet pattern, inked in its rim colour at low strength so text stays clear.
struct SkinPatternView: View {
    let pattern: Skin.Pattern
    let ink: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var p = Path()
            switch pattern {
            case .plain:
                return
            case .web:
                // Radial threads from the top centre, crossed by sagging arcs.
                let o = CGPoint(x: w / 2, y: -6)
                for i in 0...16 {
                    let a = Double.pi * Double(i) / 16
                    p.move(to: o); p.addLine(to: CGPoint(x: o.x + cos(a) * w, y: o.y + sin(a) * w))
                }
                for r in stride(from: 26.0, to: Double(w), by: 26) {
                    var first = true
                    for i in 0...16 {
                        let a = Double.pi * Double(i) / 16
                        let sag = i % 1 == 0 ? r * 0.96 : r
                        let pt = CGPoint(x: o.x + cos(a) * sag, y: o.y + sin(a) * sag)
                        if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }
                    }
                }
            case .gothic:
                // Pointed arches, like a skyline of old towers along the bottom.
                for x in stride(from: 0.0, to: Double(w), by: 34) {
                    p.move(to: CGPoint(x: x, y: h)); p.addLine(to: CGPoint(x: x, y: h * 0.6))
                    p.addQuadCurve(to: CGPoint(x: x + 17, y: h * 0.42), control: CGPoint(x: x, y: h * 0.48))
                    p.addQuadCurve(to: CGPoint(x: x + 34, y: h * 0.6), control: CGPoint(x: x + 34, y: h * 0.48))
                }
            case .rays:
                let o = CGPoint(x: w / 2, y: h * 1.1)
                for i in 0..<28 {
                    let a = Double.pi + Double.pi * Double(i) / 27
                    p.move(to: o); p.addLine(to: CGPoint(x: o.x + cos(a) * w, y: o.y + sin(a) * w))
                }
            case .hexes:
                let r = 11.0
                for row in 0...Int(h / (r * 1.5)) + 1 {
                    for col in 0...Int(w / (r * 1.73)) + 1 {
                        let cx = Double(col) * r * 1.73 + (row % 2 == 0 ? 0 : r * 0.87), cy = Double(row) * r * 1.5
                        for k in 0...6 {
                            let a = Double.pi / 3 * Double(k) + Double.pi / 6
                            let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
                            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
                        }
                    }
                }
            case .lightning:
                for x in stride(from: 30.0, to: Double(w), by: 90) {
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x - 10, y: h * 0.35)); p.addLine(to: CGPoint(x: x + 6, y: h * 0.4))
                    p.addLine(to: CGPoint(x: x - 8, y: h * 0.8))
                }
            case .sparkles, .embers, .frost, .petals, .crowns, .feathers, .scales, .waves:
                drawScattered(&p, w: w, h: h)
            }
            ctx.stroke(p, with: .color(ink.opacity(0.16)), lineWidth: 0.8)
            if pattern == .embers || pattern == .sparkles {
                // A few brighter points.
                var dots = Path()
                for i in 0..<40 {
                    let x = Self.noise(i, 1) * w, y = Self.noise(i, 2) * h, r = 0.6 + Self.noise(i, 3) * 1.4
                    dots.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
                ctx.fill(dots, with: .color(ink.opacity(pattern == .embers ? 0.35 : 0.28)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Patterns made of many small marks, placed the same way every time.
    private func drawScattered(_ p: inout Path, w: Double, h: Double) {
        switch pattern {
        case .waves:
            for y in stride(from: 10.0, to: h, by: 12) {
                p.move(to: CGPoint(x: 0, y: y))
                for x in stride(from: 0.0, through: w, by: 6) { p.addLine(to: CGPoint(x: x, y: y + sin(x / 14 + y) * 3)) }
            }
        case .scales:
            for row in 0...Int(h / 10) + 1 {
                for col in 0...Int(w / 16) + 1 {
                    let cx = Double(col) * 16 + (row % 2 == 0 ? 0 : 8), cy = Double(row) * 10
                    p.addArc(center: CGPoint(x: cx, y: cy), radius: 8, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                }
            }
        case .frost:
            for i in 0..<18 {
                let cx = Self.noise(i, 7) * w, cy = Self.noise(i, 8) * h, r = 5 + Self.noise(i, 9) * 9
                for k in 0..<6 {
                    let a = Double.pi / 3 * Double(k)
                    p.move(to: CGPoint(x: cx, y: cy)); p.addLine(to: CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
                }
            }
        case .petals:
            for i in 0..<16 {
                let cx = Self.noise(i, 4) * w, cy = Self.noise(i, 5) * h
                for k in 0..<5 {
                    let a = Double.pi * 2 / 5 * Double(k)
                    p.addEllipse(in: CGRect(x: cx + cos(a) * 4 - 3, y: cy + sin(a) * 4 - 3, width: 6, height: 6))
                }
            }
        case .crowns:
            for i in 0..<12 {
                let x = Self.noise(i, 6) * w, y = Self.noise(i, 10) * h
                p.move(to: CGPoint(x: x, y: y + 8)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + 5, y: y + 5))
                p.addLine(to: CGPoint(x: x + 10, y: y)); p.addLine(to: CGPoint(x: x + 15, y: y + 5)); p.addLine(to: CGPoint(x: x + 20, y: y))
                p.addLine(to: CGPoint(x: x + 20, y: y + 8)); p.closeSubpath()
            }
        case .feathers:
            for i in 0..<14 {
                let x = Self.noise(i, 11) * w, y = Self.noise(i, 12) * h
                p.move(to: CGPoint(x: x, y: y)); p.addQuadCurve(to: CGPoint(x: x + 22, y: y - 10), control: CGPoint(x: x + 8, y: y - 12))
                for k in 1..<5 {
                    let t = Double(k) / 5
                    p.move(to: CGPoint(x: x + 22 * t, y: y - 10 * t)); p.addLine(to: CGPoint(x: x + 22 * t - 3, y: y - 10 * t + 5))
                }
            }
        default:
            break   // sparkles and embers are dots only
        }
    }

    /// A fixed pseudo-random number in 0..<1, so a pattern never shifts between frames.
    static func noise(_ i: Int, _ salt: Int) -> Double {
        let v = sin(Double(i * 127 + salt * 311) * 12.9898) * 43758.5453
        return v - v.rounded(.down)
    }
}

extension Color {
    /// This colour moved `amount` (0…1) of the way toward `other`.
    func mixed(with other: Color, _ amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black, b = NSColor(other).usingColorSpace(.sRGB) ?? .white
        return Color(a.blended(withFraction: amount, of: b) ?? a)
    }
}

private struct IslandAccentKey: EnvironmentKey { static let defaultValue: Color = .blue }
extension EnvironmentValues {
    /// Toggles and highlights on the island: blue, or the skin's accent.
    var islandAccent: Color {
        get { self[IslandAccentKey.self] }
        set { self[IslandAccentKey.self] = newValue }
    }
}

/// Settings › Appearance › Skin: every skin as a little island, by collection.
struct SkinPicker: View {
    @EnvironmentObject var prefs: Preferences
    @Environment(\.colorScheme) private var scheme
    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                swatch(nil)
            }
            ForEach(Skin.Collection.allCases) { collection in
                VStack(alignment: .leading, spacing: 8) {
                    Text(collection.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(Skin.all.filter { $0.collection == collection }) { swatch($0) }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func swatch(_ skin: Skin?) -> some View {
        let selected = prefs.skinID == (skin?.id ?? "")
        return Button {
            withAnimation(.island) { prefs.skinID = skin?.id ?? "" }
        } label: {
            VStack(spacing: 6) {
                if let skin {
                    SkinArtIcon(skin: skin, size: 64)
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06))
                        .overlay(Image(systemName: "nosign").foregroundStyle(.secondary))
                        .frame(width: 52, height: 52).frame(width: 64, height: 64)
                }
                Text(skin?.name ?? "None").font(.caption).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? Color.accentColor.opacity(0.15) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(skin.map { "\($0.name) skin" } ?? "No skin")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A skin on the island (see `Skin`). Layers, quietest first: the body (unless the material
/// draws its own), the motif along the lower edge and a faint emblem once the island is open,
/// then the metal rim and the signature hairline that show at every size.
struct SkinSurface<S: Shape>: View {
    let skin: Skin
    let shape: S
    /// False when the material (Liquid Glass) already paints the body.
    var drawBody = true
    /// Clear: only the rim and hairline.
    var minimal = false
    var raised = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let open = size.height >= 60 && !minimal
            ZStack {
                if drawBody { shape.fill(skin.gradient(scheme)) }
                if open {
                    motif(size).clipShape(shape)
                    // Perch's own skin keeps its mark for the icon: the island itself stays clean.
                    if size.height >= 120, skin.collection != .perch, let emblem = skin.emblem { watermark(emblem, size).clipShape(shape) }
                }
                hairline(size).clipShape(shape)
            }
            .overlay(rim)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var ink: Color { scheme == .dark ? skin.metal[1] : skin.deep }

    /// The rim: the skin's metal along the sides and bottom, fading out toward the camera so the
    /// island still merges with the notch.
    private var rim: some View {
        shape.stroke(LinearGradient(stops: [.init(color: skin.metal[1].opacity(0), location: 0),
                                            .init(color: skin.metal[1].opacity(raised ? 0.75 : 0.55), location: 0.45),
                                            .init(color: skin.metal[0].opacity(raised ? 0.9 : 0.7), location: 1)],
                                    startPoint: .top, endPoint: .bottom),
                     lineWidth: raised ? 1.2 : 1)
    }

    /// The signature along the very bottom edge: scarf colours, the house metal, or the hero's accent.
    private func hairline(_ size: CGSize) -> some View {
        Canvas { ctx, size in
            let y = size.height - 2.2, h: CGFloat = 1.6
            let rect = CGRect(x: 0, y: y, width: size.width, height: h)
            switch skin.motif {
            case .scarf(let a, let b):
                var x: CGFloat = 0, i = 0
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: 7, height: h)), with: .color(i % 2 == 0 ? a : b))
                    x += 7; i += 1
                }
            case .engraved, .signature:
                ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: skin.metal), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            case .ichimatsu(let a, _):
                var x: CGFloat = 0, i = 0
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: 5, height: h)), with: .color(i % 2 == 0 ? a : skin.metal[0]))
                    x += 5; i += 1
                }
            case .gems:
                let colours = SkinMomentView.gemColours
                var x: CGFloat = 0, i = 0
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: size.width / 6, height: h)), with: .color(colours[i % 6].opacity(0.9)))
                    x += size.width / 6; i += 1
                }
            default:
                ctx.fill(Path(rect), with: .color(skin.accent.opacity(0.9)))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The emblem, large and faint, cropped by the leading edge, away from the footer controls.
    private func watermark(_ emblem: Emblem, _ size: CGSize) -> some View {
        let side = size.height * 0.95
        return emblem.path(in: CGRect(x: -side * 0.22, y: size.height - side * 0.92, width: side, height: side))
            .fill(LinearGradient(colors: scheme == .dark ? skin.metal : [skin.deep, skin.deep], startPoint: .top, endPoint: .bottom))
            .opacity(scheme == .dark ? 0.10 : 0.08)
    }

    /// The world's motif, along the lower edge.
    private func motif(_ size: CGSize) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            switch skin.motif {
            case .scarf(let a, let b):
                // A scarf's hem: horizontal bands, wide in the house colour, thin in its metal.
                let bands: [(CGFloat, Color)] = [(2, b), (5, a), (2, b), (2, a), (2, b)]
                var y = h - 15
                for (height, colour) in bands {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: height)), with: .color(colour.opacity(scheme == .dark ? 0.85 : 0.6)))
                    y += height
                }
            case .engraved:
                // A double engraved line with lozenges between, inset from the bottom edge.
                let y1 = h - 13, y2 = h - 7
                for y in [y1, y2] { ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.8)), with: .color(ink.opacity(0.45))) }
                var x: CGFloat = 10
                while x < w {
                    var d = Path()
                    let my = (y1 + y2) / 2
                    d.move(to: CGPoint(x: x, y: my - 2.4)); d.addLine(to: CGPoint(x: x + 2.4, y: my))
                    d.addLine(to: CGPoint(x: x, y: my + 2.4)); d.addLine(to: CGPoint(x: x - 2.4, y: my)); d.closeSubpath()
                    ctx.fill(d, with: .color(ink.opacity(0.5)))
                    x += 18
                }
                // Brushed grain over the whole body, barely there.
                for i in 0..<90 {
                    let y = SkinPatternView.noise(i, 41) * h
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.5)), with: .color(.white.opacity(scheme == .dark ? 0.018 : 0.03)))
                }
            case .web:
                // Threads from the lower trailing corner, fading toward the middle.
                let o = CGPoint(x: w + 6, y: h + 6)
                var web = Path()
                for i in 0...9 {
                    let a = Double.pi + Double.pi / 2 * Double(i) / 9
                    web.move(to: o); web.addLine(to: CGPoint(x: o.x + cos(a) * w * 0.34, y: o.y + sin(a) * w * 0.34))
                }
                for r in stride(from: 22.0, through: Double(w) * 0.30, by: 20) {
                    for i in 0..<9 {
                        let a0 = Double.pi + Double.pi / 2 * Double(i) / 9, a1 = Double.pi + Double.pi / 2 * Double(i + 1) / 9
                        let p0 = CGPoint(x: o.x + cos(a0) * r, y: o.y + sin(a0) * r), p1 = CGPoint(x: o.x + cos(a1) * r, y: o.y + sin(a1) * r)
                        let mid = CGPoint(x: (p0.x + p1.x) / 2 + (o.x - (p0.x + p1.x) / 2) * 0.08, y: (p0.y + p1.y) / 2 + (o.y - (p0.y + p1.y) / 2) * 0.08)
                        web.move(to: p0); web.addQuadCurve(to: p1, control: mid)
                    }
                }
                ctx.stroke(web, with: .radialGradient(Gradient(colors: [skin.accent.opacity(0.38), skin.accent.opacity(0)]),
                                                       center: o, startRadius: 0, endRadius: w * 0.32), lineWidth: 0.7)
            case .noirCity:
                // Rain, a searchlight from the trailing side, a gothic skyline along the bottom.
                for i in 0..<60 {
                    let x = SkinPatternView.noise(i, 51) * w, y = SkinPatternView.noise(i, 52) * h
                    var l = Path(); l.move(to: CGPoint(x: x, y: y)); l.addLine(to: CGPoint(x: x - 3, y: y + 9))
                    ctx.stroke(l, with: .color(.white.opacity(0.06)), lineWidth: 0.7)
                }
                var beam = Path()
                beam.move(to: CGPoint(x: w - 60, y: h)); beam.addLine(to: CGPoint(x: w - 48, y: h))
                beam.addLine(to: CGPoint(x: w - 140, y: 0)); beam.addLine(to: CGPoint(x: w - 230, y: 0)); beam.closeSubpath()
                ctx.fill(beam, with: .linearGradient(Gradient(colors: [skin.accent.opacity(0.0), skin.accent.opacity(0.10)]),
                                                     startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
                var city = Path()
                var x: CGFloat = 0, i = 0
                while x < w {
                    let tw = 16 + SkinPatternView.noise(i, 53) * 22, th = 8 + SkinPatternView.noise(i, 54) * 16
                    city.move(to: CGPoint(x: x, y: h)); city.addLine(to: CGPoint(x: x, y: h - th))
                    city.addLine(to: CGPoint(x: x + tw / 2, y: h - th - 6)); city.addLine(to: CGPoint(x: x + tw, y: h - th))
                    city.addLine(to: CGPoint(x: x + tw, y: h)); city.closeSubpath()
                    x += tw + 2; i += 1
                }
                ctx.fill(city, with: .color(.black.opacity(0.75)))
            case .cape:
                // A red cape sweeping down the trailing side; a sunrise glow low in the middle.
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                         with: .radialGradient(Gradient(colors: [Color(hex: "#FFD43B").opacity(0.22), .clear]),
                                               center: CGPoint(x: w / 2, y: h), startRadius: 0, endRadius: w * 0.3))
                var cape = Path()
                cape.move(to: CGPoint(x: w - 10, y: 0))
                cape.addQuadCurve(to: CGPoint(x: w - 34, y: h), control: CGPoint(x: w - 6, y: h * 0.6))
                cape.addLine(to: CGPoint(x: w, y: h)); cape.addLine(to: CGPoint(x: w, y: 0)); cape.closeSubpath()
                ctx.fill(cape, with: .linearGradient(Gradient(colors: [Color(hex: "#C8161F").opacity(0.1), Color(hex: "#C8161F").opacity(0.75)]),
                                                     startPoint: CGPoint(x: w, y: 0), endPoint: CGPoint(x: w, y: h)))
            case .armour:
                // Panel seams in gold along the bottom band; a small reactor in the top-leading
                // corner, which the camera row keeps free on every page.
                var seams = Path()
                let y0 = h - 14
                seams.move(to: CGPoint(x: 0, y: y0 + 4)); seams.addLine(to: CGPoint(x: w * 0.3, y: y0))
                seams.addLine(to: CGPoint(x: w * 0.7, y: y0)); seams.addLine(to: CGPoint(x: w, y: y0 + 4))
                seams.move(to: CGPoint(x: w * 0.3, y: y0)); seams.addLine(to: CGPoint(x: w * 0.27, y: h))
                seams.move(to: CGPoint(x: w * 0.7, y: y0)); seams.addLine(to: CGPoint(x: w * 0.73, y: h))
                ctx.stroke(seams, with: .color(skin.metal[1].opacity(0.45)), lineWidth: 0.9)
                let c = CGPoint(x: 22, y: 20)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 18, y: c.y - 18, width: 36, height: 36)),
                         with: .radialGradient(Gradient(colors: [skin.accent.opacity(0.4), .clear]), center: c, startRadius: 0, endRadius: 18))
                for r in [4.0, 7.5] { ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(skin.accent.opacity(0.85)), lineWidth: 1) }
            case .storm:
                for i in 0..<10 {
                    let x = i < 5 ? SkinPatternView.noise(i, 61) * w * 0.3 : w - SkinPatternView.noise(i, 62) * w * 0.3
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 40, y: -18 + SkinPatternView.noise(i, 63) * 14, width: 80, height: 36)),
                             with: .color(.white.opacity(0.05)))
                }
                var bolt = Path()
                let pts: [(CGFloat, CGFloat)] = [(30, 4), (20, 18), (27, 19), (16, 36)]
                bolt.move(to: CGPoint(x: pts[0].0, y: pts[0].1)); pts.dropFirst().forEach { bolt.addLine(to: CGPoint(x: $0.0, y: $0.1)) }
                ctx.stroke(bolt, with: .color(skin.accent.opacity(0.25)), lineWidth: 4)
                ctx.stroke(bolt, with: .color(skin.accent.opacity(0.85)), lineWidth: 1.1)
                var crackle = Path()
                var x: CGFloat = 0
                crackle.move(to: CGPoint(x: 0, y: h - 7))
                while x < w { x += 9; crackle.addLine(to: CGPoint(x: x, y: h - 7 + (SkinPatternView.noise(Int(x), 64) - 0.5) * 6)) }
                ctx.stroke(crackle, with: .color(skin.accent.opacity(0.35)), lineWidth: 0.8)
            case .signature:
                // Apple restraint: a soft glow rising under the camera and nothing else.
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                         with: .radialGradient(Gradient(colors: [skin.metal[1].opacity(scheme == .dark ? 0.10 : 0.14), .clear]),
                                               center: CGPoint(x: w / 2, y: h + 20), startRadius: 0, endRadius: w * 0.42))
            case .gems:
                // A gold band low on the island with six gems set in it, dim until a moment lights them.
                let y = h - 10
                ctx.fill(Path(CGRect(x: w * 0.25, y: y - 0.5, width: w * 0.5, height: 1)), with: .color(skin.metal[1].opacity(0.45)))
                for (i, c) in SkinMomentView.gemColours.enumerated() {
                    let p = CGPoint(x: w * (0.3 + 0.08 * CGFloat(i)), y: y)
                    var gem = Path()
                    gem.move(to: CGPoint(x: p.x, y: p.y - 3.5)); gem.addLine(to: CGPoint(x: p.x + 2.8, y: p.y))
                    gem.addLine(to: CGPoint(x: p.x, y: p.y + 3.5)); gem.addLine(to: CGPoint(x: p.x - 2.8, y: p.y)); gem.closeSubpath()
                    ctx.fill(gem, with: .color(c.opacity(0.55)))
                    ctx.stroke(gem, with: .color(skin.metal[0].opacity(0.5)), lineWidth: 0.6)
                }
            case .swirl:
                // A spiral mark in the trailing lower corner and a running stripe along the hem.
                var spiral = Path()
                let c = CGPoint(x: w - 34, y: h - 30)
                for k in 0...80 {
                    let a = Double(k) / 80 * .pi * 5, r = 2 + Double(k) / 80 * 22
                    let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    k == 0 ? spiral.move(to: pt) : spiral.addLine(to: pt)
                }
                ctx.stroke(spiral, with: .color(skin.accent.opacity(0.32)), lineWidth: 1.4)
                ctx.fill(Path(CGRect(x: 0, y: h - 12, width: w, height: 4)), with: .color(skin.accent.opacity(scheme == .dark ? 0.55 : 0.4)))
            case .ichimatsu(let a, let b):
                // The checked weave, two rows deep along the hem.
                let cell: CGFloat = 6
                for row in 0..<2 {
                    var x: CGFloat = 0, i = row
                    while x < w {
                        ctx.fill(Path(CGRect(x: x, y: h - 15 + CGFloat(row) * cell, width: cell, height: cell)),
                                 with: .color((i % 2 == 0 ? a : b).opacity(scheme == .dark ? 0.85 : 0.55)))
                        x += cell; i += 1
                    }
                }
            case .aura:
                // Flame tongues of energy rising from the hem, brightest in the middle.
                for i in 0..<34 {
                    let x = CGFloat(i) / 33 * w
                    let tall = 8 + SkinPatternView.noise(i, 71) * 18 * (1 - abs(Double(x / w) - 0.5))
                    var tongue = Path()
                    tongue.move(to: CGPoint(x: x - 6, y: h)); tongue.addQuadCurve(to: CGPoint(x: x + 2, y: h - tall), control: CGPoint(x: x - 4, y: h - tall * 0.5))
                    tongue.addQuadCurve(to: CGPoint(x: x + 6, y: h), control: CGPoint(x: x + 5, y: h - tall * 0.4)); tongue.closeSubpath()
                    ctx.fill(tongue, with: .color(skin.accent.opacity(0.16)))
                }
            case .hud:
                // Cockpit brackets in the lower corners and a short run of warning stripes.
                var brackets = Path()
                for (x, dir) in [(CGFloat(10), CGFloat(1)), (w - 10, -1)] {
                    brackets.move(to: CGPoint(x: x, y: h - 26)); brackets.addLine(to: CGPoint(x: x, y: h - 8)); brackets.addLine(to: CGPoint(x: x + 16 * dir, y: h - 8))
                }
                ctx.stroke(brackets, with: .color(skin.accent.opacity(0.6)), lineWidth: 1.2)
                var x = w * 0.38
                while x < w * 0.62 {
                    var stripe = Path()
                    stripe.move(to: CGPoint(x: x, y: h - 6)); stripe.addLine(to: CGPoint(x: x + 5, y: h - 6))
                    stripe.addLine(to: CGPoint(x: x + 9, y: h - 12)); stripe.addLine(to: CGPoint(x: x + 4, y: h - 12)); stripe.closeSubpath()
                    ctx.fill(stripe, with: .color(Color(hex: "#FF9A3D").opacity(0.5)))
                    x += 10
                }
            case .stage:
                // Beams fanning up from the stage and a sea of light-sticks along the hem.
                for (i, x) in [0.18, 0.4, 0.62, 0.84].enumerated() {
                    let base = CGPoint(x: w * x, y: h)
                    var beam = Path()
                    let lean = CGFloat(i % 2 == 0 ? -1 : 1) * w * 0.08
                    beam.move(to: CGPoint(x: base.x - 3, y: h)); beam.addLine(to: CGPoint(x: base.x + 3, y: h))
                    beam.addLine(to: CGPoint(x: base.x + lean + 26, y: 0)); beam.addLine(to: CGPoint(x: base.x + lean - 26, y: 0)); beam.closeSubpath()
                    ctx.fill(beam, with: .linearGradient(Gradient(colors: [skin.accent.opacity(0.14), .clear]), startPoint: base, endPoint: CGPoint(x: base.x, y: 0)))
                }
                var x: CGFloat = 6, i = 0
                while x < w {
                    let y = h - 8 - SkinPatternView.noise(i, 81) * 4
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(skin.accent.opacity(0.75)))
                    x += 9; i += 1
                }
            }
        }
        .overlay(alignment: .bottom) {
            if skin.texture != .plain {
                SkinPatternView(pattern: skin.texture, ink: ink)
                    .frame(height: min(44, size.height * 0.24))
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
