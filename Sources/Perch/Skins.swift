import SwiftUI

/// Island skins: a colour story, a rim glow, an accent and a quiet pattern, drawn by Perch
/// itself (no images). Inspired by heroes, wizards and great houses, but every name, colour
/// pairing and motif here is our own: no franchise names, logos, emblems or sigils, which
/// belong to their owners and can't ship without a licence.
struct Skin: Identifiable, Equatable {
    enum Collection: String, CaseIterable, Identifiable {
        case heroes = "Heroes", wizarding = "Wizarding", houses = "Great Houses"
        var id: String { rawValue }
    }

    enum Pattern { case web, gothic, rays, hexes, lightning, sparkles, frost, embers, waves, petals, scales, crowns, feathers, plain }

    let id: String
    let name: String
    let collection: Collection
    let top: Color
    let bottom: Color
    /// The rim, the pattern's ink and the glow when the island is open.
    let rim: Color
    /// Toggles and highlights on the island.
    let accent: Color
    let pattern: Pattern
    /// For the gallery.
    let symbol: String

    static func find(_ id: String) -> Skin? { all.first { $0.id == id } }

    /// The body's gradient. Light appearance gets a pale version of the same colours, so the
    /// island's dark text stays readable; Dark gets the full colours under light text.
    func gradient(_ scheme: ColorScheme) -> LinearGradient {
        let colors = scheme == .dark ? [top, bottom] : [top.mixed(with: .white, 0.82), bottom.mixed(with: .white, 0.74)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private static func c(_ hex: String) -> Color { Color(hex: hex) }

    static let all: [Skin] = [
        // Heroes
        Skin(id: "web-slinger", name: "Web Slinger", collection: .heroes, top: c("#B3121F"), bottom: c("#1B2F8F"),
             rim: c("#FF4655"), accent: c("#FF3B48"), pattern: .web, symbol: "network"),
        Skin(id: "night-guardian", name: "Night Guardian", collection: .heroes, top: c("#24262B"), bottom: c("#07080A"),
             rim: c("#F5C518"), accent: c("#F5C518"), pattern: .gothic, symbol: "moon.stars.fill"),
        Skin(id: "sky-hero", name: "Sky Hero", collection: .heroes, top: c("#1E4FD8"), bottom: c("#0B2266"),
             rim: c("#FFD43B"), accent: c("#E8262E"), pattern: .rays, symbol: "sun.max.fill"),
        Skin(id: "iron-core", name: "Iron Core", collection: .heroes, top: c("#9E1B1B"), bottom: c("#3A0A0A"),
             rim: c("#F2B533"), accent: c("#63E6FF"), pattern: .hexes, symbol: "circle.circle.fill"),
        Skin(id: "thunder-god", name: "Thunder God", collection: .heroes, top: c("#2E3D57"), bottom: c("#121A28"),
             rim: c("#9FD3FF"), accent: c("#C0392B"), pattern: .lightning, symbol: "bolt.fill"),

        // Wizarding (the four houses' colours, by their animals)
        Skin(id: "lions-courage", name: "Lion's Courage", collection: .wizarding, top: c("#7A0E16"), bottom: c("#3B0509"),
             rim: c("#E8B34B"), accent: c("#E8B34B"), pattern: .sparkles, symbol: "shield.lefthalf.filled"),
        Skin(id: "serpents-cunning", name: "Serpent's Cunning", collection: .wizarding, top: c("#0F4D33"), bottom: c("#052216"),
             rim: c("#C9D1D6"), accent: c("#9FB8AD"), pattern: .scales, symbol: "drop.fill"),
        Skin(id: "eagles-wit", name: "Eagle's Wit", collection: .wizarding, top: c("#1A2D63"), bottom: c("#0B1430"),
             rim: c("#C08A4E"), accent: c("#C08A4E"), pattern: .sparkles, symbol: "sparkles"),
        Skin(id: "badgers-loyalty", name: "Badger's Loyalty", collection: .wizarding, top: c("#3A3218"), bottom: c("#121007"),
             rim: c("#F0C419"), accent: c("#F0C419"), pattern: .sparkles, symbol: "leaf.fill"),

        // Great Houses (colours and creatures; no sigils)
        Skin(id: "frost-wolf", name: "Frost Wolf", collection: .houses, top: c("#4A5560"), bottom: c("#1A2027"),
             rim: c("#DDE8F0"), accent: c("#B8D4E8"), pattern: .frost, symbol: "snowflake"),
        Skin(id: "golden-lion", name: "Golden Lion", collection: .houses, top: c("#8E1218"), bottom: c("#40070A"),
             rim: c("#F3C14B"), accent: c("#F3C14B"), pattern: .crowns, symbol: "crown.fill"),
        Skin(id: "dragonfire", name: "Dragonfire", collection: .houses, top: c("#1C0F0F"), bottom: c("#050303"),
             rim: c("#E2331C"), accent: c("#FF5A36"), pattern: .embers, symbol: "flame.fill"),
        Skin(id: "storm-stag", name: "Storm Stag", collection: .houses, top: c("#3E3410"), bottom: c("#100D05"),
             rim: c("#F4D03F"), accent: c("#F4D03F"), pattern: .lightning, symbol: "cloud.bolt.fill"),
        Skin(id: "kraken-tide", name: "Kraken Tide", collection: .houses, top: c("#14373C"), bottom: c("#061517"),
             rim: c("#C9A227"), accent: c("#C9A227"), pattern: .waves, symbol: "water.waves"),
        Skin(id: "rose-garden", name: "Rose Garden", collection: .houses, top: c("#1F5130"), bottom: c("#0B2112"),
             rim: c("#E6C35C"), accent: c("#E6C35C"), pattern: .petals, symbol: "camera.macro"),
        Skin(id: "desert-sun", name: "Desert Sun", collection: .houses, top: c("#B9461C"), bottom: c("#5A1C0A"),
             rim: c("#FFB03B"), accent: c("#FFB03B"), pattern: .rays, symbol: "sun.horizon.fill"),
        Skin(id: "river-trout", name: "River Trout", collection: .houses, top: c("#1D3F7A"), bottom: c("#4A1018"),
             rim: c("#B8C7E0"), accent: c("#D23A47"), pattern: .waves, symbol: "fish.fill"),
        Skin(id: "sky-falcon", name: "Sky Falcon", collection: .houses, top: c("#2F5D9E"), bottom: c("#13294F"),
             rim: c("#E9F1FA"), accent: c("#9CC3F0"), pattern: .feathers, symbol: "bird.fill"),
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
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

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
                ZStack {
                    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    if let skin {
                        shape.fill(skin.gradient(scheme))
                        SkinPatternView(pattern: skin.pattern, ink: scheme == .dark ? skin.rim : skin.bottom).clipShape(shape)
                        shape.strokeBorder(skin.rim.opacity(0.7), lineWidth: 1)
                        Image(systemName: skin.symbol).font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(scheme == .dark ? skin.rim : skin.bottom)
                    } else {
                        shape.fill(Color.primary.opacity(0.06))
                        shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                        Image(systemName: "nosign").foregroundStyle(.secondary)
                    }
                }
                .frame(height: 46)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
                Text(skin?.name ?? "None").font(.caption).lineLimit(1).foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(skin.map { "\($0.name) skin" } ?? "No skin")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A skin's icon: Perch's mark (a squircle with the notch pill) in the skin's colours, pattern
/// and rim, with its motif below the pill. Drawn on Apple's icon grid at any size.
struct SkinIcon: View {
    let skin: Skin
    var size: CGFloat = 64

    var body: some View {
        let body = size * 824 / 1024
        let radius = body * 185 / 824
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [skin.top.mixed(with: .white, 0.08), skin.bottom], startPoint: .top, endPoint: .bottom))
            SkinPatternView(pattern: skin.pattern, ink: skin.rim)
                .frame(width: body * 1.6, height: body * 1.6)   // drawn larger, so marks stay fine at icon size
                .scaleEffect(1 / 1.6)
                .frame(width: body, height: body)
                .clipShape(shape)
            shape.strokeBorder(LinearGradient(colors: [skin.rim.opacity(0.9), skin.rim.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                               lineWidth: max(1, body * 0.012))
            VStack(spacing: body * 0.1) {
                Capsule().fill(Color.white.opacity(0.92))
                    .frame(width: body * 0.48, height: body * 0.148)
                    .shadow(color: skin.rim.opacity(0.6), radius: body * 0.03)
                Image(systemName: skin.symbol)
                    .font(.system(size: body * 0.3, weight: .semibold))
                    .foregroundStyle(skin.rim)
                    .shadow(color: skin.rim.opacity(0.5), radius: body * 0.04)
            }
            .offset(y: -body * 0.02)
        }
        .frame(width: body, height: body)
        .shadow(color: .black.opacity(0.3), radius: size * 0.012, y: size * 0.012)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The icon as an image, for the app icon and for export.
    @MainActor
    func image(pixels: CGFloat) -> NSImage? {
        let renderer = ImageRenderer(content: SkinIcon(skin: skin, size: pixels))
        renderer.scale = 1
        return renderer.nsImage
    }
}
