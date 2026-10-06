import SwiftUI

/// Skin moments: each skin's world reacts when something happens on the island. An owl brings
/// the wizarding post, a raven the houses' news, a web-line zips to the island, a searchlight
/// sweeps, a reactor fires. All original drawings; nothing here copies a franchise's footage.
///
/// UI UX Pro Max motion rules: every moment answers an action (`motion-meaning`), lasts under a
/// second or so (`duration-timing`), moves one or two things (`excessive-motion`), never takes
/// the pointer (`no-blocking-animation`), and is skipped with Reduce Motion. A moment runs a
/// timeline only while it plays, so an idle island costs nothing.
enum SkinEvent: Equatable { case open, close, page(forward: Bool), alert }

enum SkinEffect: Equatable {
    case sparkTrail([Color])
    case carrier(Emblem, [Color])
    case bannerUnfurl(Emblem, [Color])
    case fireBreath, frostCreep, waveRipple
    case webShot(fromLeading: Bool)
    case searchSweep, streak, repulsor, lightning, scanLine
    case gems, dust, shimmer
    case petals([Color]), slash(Color), lightsticks(Color), aura(Color)

    var duration: Double {
        switch self {
        case .lightning, .slash: return 0.5
        // Leaving is quicker than arriving.
        case .dust: return 0.6
        case .webShot, .repulsor, .scanLine, .streak: return 0.75
        case .carrier, .searchSweep, .petals, .lightsticks: return 1.2
        default: return 1.0
        }
    }
}

struct SkinMomentRun: Equatable {
    let id = UUID()
    let effect: SkinEffect
    let start = Date()
}

extension Skin {
    /// What this skin does for an event (nil: nothing, which is often the right answer).
    func effect(for event: SkinEvent) -> SkinEffect? {
        switch collection {
        case .perch:
            // Apple restraint: one soft sweep of light when the island opens or brings news.
            switch event {
            case .open, .alert: return .shimmer
            default: return nil
            }
        case .wizarding:
            switch event {
            case .open, .page: return .sparkTrail(metal)
            case .alert: return .carrier(.owl, [Color(hex: "#F3E9D6"), Color(hex: "#B8A27A")])
            case .close: return nil
            }
        case .houses:
            switch event {
            case .open:
                switch id {
                case "dragonfire": return .fireBreath
                case "frost-wolf": return .frostCreep
                case "kraken-tide", "river-trout": return .waveRipple
                default: return emblem.map { .bannerUnfurl($0, metal) }
                }
            case .alert: return .carrier(.raven, [Color(hex: "#2B2D33"), Color(hex: "#0B0C0F")])
            default: return nil
            }
        case .heroes:
            switch (id, event) {
            case ("web-slinger", .open), ("web-slinger", .alert): return .webShot(fromLeading: false)
            case ("web-slinger", .page(let forward)): return .webShot(fromLeading: !forward)
            case ("night-guardian", .open), ("night-guardian", .alert): return .searchSweep
            case ("sky-hero", .open), ("sky-hero", .page): return .streak
            case ("iron-core", .open): return .repulsor
            case ("iron-core", .page): return .scanLine
            case ("thunder-god", .open), ("thunder-god", .alert): return .lightning
            case ("six-gems", .open), ("six-gems", .alert): return .gems
            case ("six-gems", .close): return .dust
            default: return nil
            }
        case .anime:
            switch (id, event) {
            case ("shadow-runner", .open), ("shadow-runner", .page): return .aura(accent)
            case ("sakura-blade", .open): return .slash(Color(hex: "#7FE3C0"))
            case ("sakura-blade", .page), ("sakura-blade", .alert): return .petals([Color(hex: "#FFC2D6"), Color(hex: "#FF8FB3")])
            case ("ki-surge", .open), ("ki-surge", .alert): return .aura(Color(hex: "#FFD84A"))
            case ("mecha-pilot", .open): return .scanLine
            case ("mecha-pilot", .alert): return .aura(Color(hex: "#9CFF6E"))
            default: return nil
            }
        case .stage:
            switch event {
            case .open, .alert: return .lightsticks(accent)
            case .page: return .sparkTrail([Color(hex: "#E9D5FF"), accent])
            case .close: return nil
            }
        }
    }
}

/// Draws a running moment over the island's window. Never takes the pointer.
struct SkinMomentView: View {
    static let gemColours = ["#B65CFF", "#3D7BFF", "#FF3B48", "#FF9A2E", "#3DDC6A", "#FFD43B"].map { Color(hex: $0) }
    let run: SkinMomentRun
    /// The island's frame in this view's coordinates.
    let island: CGRect

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = min(max(timeline.date.timeIntervalSince(run.start) / run.effect.duration, 0), 1)
                SkinMomentView.draw(run.effect, t: t, island: island, size: size, ctx: &ctx, seed: run.id.hashValue)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: drawing

    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func easeInOut(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
    /// Fades in over the first `a` of the time and out over the last `b`.
    static func envelope(_ t: Double, in a: Double = 0.15, out b: Double = 0.3) -> Double {
        min(t / a, (1 - t) / b, 1)
    }
    static func n(_ i: Int, _ salt: Int) -> Double { SkinPatternView.noise(i, salt) }

    static func star(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        for k in 0..<8 {
            let a = Double.pi / 4 * Double(k) - .pi / 2
            let rr = k % 2 == 0 ? r : r * 0.32
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }

    static func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
    }

    static func draw(_ effect: SkinEffect, t: Double, island I: CGRect, size: CGSize, ctx: inout GraphicsContext, seed: Int) {
        let env = envelope(t)
        switch effect {
        case .sparkTrail(let colors):
            // A wand-flick: a bright head arcs along the island's lower edge, shedding sparks.
            // Along the rim and just beneath it, so the sparks never sit on the footer's controls.
            let a = CGPoint(x: I.minX + 20, y: I.maxY - 1), b = CGPoint(x: I.maxX - 20, y: I.maxY - 3)
            let c = CGPoint(x: I.midX, y: I.maxY + 26)
            let head = easeOut(min(t * 1.25, 1))
            for i in 0..<34 {
                let lag = Double(i) / 34 * 0.45
                let pos = max(head - lag, 0)
                guard pos > 0 else { continue }
                var p = bezier(a, c, b, pos)
                p.x += (n(i, 3) - 0.5) * 10 * lag * 3; p.y += (n(i, 4) - 0.5) * 10 * lag * 3 + lag * 14
                let alpha = (1 - lag / 0.45) * env
                let colour = colors[i % colors.count]
                ctx.fill(star(p, CGFloat(1.5 + (1 - lag / 0.45) * 3.5)), with: .color(colour.opacity(alpha)))
            }
            let hp = bezier(a, c, b, head)
            ctx.fill(Path(ellipseIn: CGRect(x: hp.x - 10, y: hp.y - 10, width: 20, height: 20)),
                     with: .radialGradient(Gradient(colors: [.white.opacity(env), colors[0].opacity(0)]), center: hp, startRadius: 0, endRadius: 10))

        case .carrier(let emblem, let colors):
            // A bird flies in from the screen's leading edge and alights on the island's corner.
            // It perches just beneath the island's leading corner, clear of the alert's words.
            let from = CGPoint(x: -40, y: I.maxY + 90), to = CGPoint(x: I.minX + 4, y: I.maxY + 14)
            let ctrl = CGPoint(x: I.minX * 0.5, y: I.maxY - 20)
            let p = bezier(from, ctrl, to, easeInOut(min(t / 0.8, 1)))
            let s: CGFloat = 38 * (t > 0.8 ? CGFloat(1 - (t - 0.8) / 0.2 * 0.6) : 1)
            let flap = 1 + 0.25 * sin(t * 40)
            var bird = ctx
            bird.translateBy(x: p.x, y: p.y)
            bird.scaleBy(x: 1, y: CGFloat(flap))
            bird.addFilter(.shadow(color: .black.opacity(0.4), radius: 4, y: 3))
            bird.fill(emblem.path(in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)),
                      with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: -s / 2), endPoint: CGPoint(x: 0, y: s / 2)))
            bird.opacity = t > 0.85 ? (1 - t) / 0.15 : 1

        case .bannerUnfurl(let emblem, let metal):
            // The house banner drops into the island's leading side, then furls away.
            // It unrolls from the island's lower edge, like a banner from a castle wall.
            let w: CGFloat = 34, full: CGFloat = 52
            let drop = easeOut(min(t / 0.45, 1)) * full
            let x = I.minX + 34, y = I.maxY - 3
            var banner = Path()
            banner.move(to: CGPoint(x: x, y: y)); banner.addLine(to: CGPoint(x: x + w, y: y))
            banner.addLine(to: CGPoint(x: x + w, y: y + drop)); banner.addLine(to: CGPoint(x: x + w / 2, y: y + drop - 8))
            banner.addLine(to: CGPoint(x: x, y: y + drop)); banner.closeSubpath()
            var layer = ctx
            layer.opacity = env
            layer.fill(banner, with: .linearGradient(Gradient(colors: [metal[1], metal[2]]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + full)))
            if drop > full * 0.6 {
                layer.fill(emblem.path(in: CGRect(x: x + 5, y: y + 9, width: w - 10, height: w - 10)), with: .color(.black.opacity(0.6)))
            }
            layer.fill(Path(CGRect(x: x - 4, y: y - 2, width: w + 8, height: 3)), with: .color(metal[0]))

        case .fireBreath:
            // A gust of dragon fire rolls along the island's lower edge.
            for i in 0..<60 {
                let life = Double(i) / 60
                let local = t * 1.4 - life * 0.4
                guard local > 0, local < 1 else { continue }
                let x = I.minX + CGFloat(local) * I.width
                let y = I.maxY + 4 - CGFloat(n(i, 7) * 12 + local * 6)
                let r = CGFloat(3 + n(i, 8) * 7) * CGFloat(1 - local * 0.5)
                let c = local < 0.3 ? Color(hex: "#FFE27A") : (local < 0.7 ? Color(hex: "#FF7A2E") : Color(hex: "#C2311C"))
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [c.opacity(0.85 * env), c.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }

        case .frostCreep:
            // Frost crystals grow along the lower edge from both corners toward the middle.
            let grown = easeOut(min(t / 0.6, 1))
            for i in 0..<26 {
                let side: CGFloat = i % 2 == 0 ? 0 : 1
                let along = CGFloat(i / 2) / 13
                guard along < CGFloat(grown) else { continue }
                let x = side == 0 ? I.minX + 10 + along * I.width / 2 : I.maxX - 10 - along * I.width / 2
                let c = CGPoint(x: x, y: I.maxY - 1 + CGFloat(n(i, 9) - 0.5) * 10)
                var crystal = Path()
                let r = CGFloat(4 + n(i, 10) * 7)
                for k in 0..<6 {
                    let a = Double.pi / 3 * Double(k)
                    crystal.move(to: c); crystal.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                }
                ctx.stroke(crystal, with: .color(Color(hex: "#E8F4FF").opacity(0.85 * env)), lineWidth: 0.9)
            }

        case .waveRipple:
            for k in 0..<3 {
                let local = t * 1.3 - Double(k) * 0.15
                guard local > 0, local < 1 else { continue }
                let r = CGFloat(local) * I.width * 0.6
                var arc = Path()
                arc.addArc(center: CGPoint(x: I.midX, y: I.maxY + 6), radius: r, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
                ctx.stroke(arc, with: .color(Color(hex: "#9FE3D9").opacity((1 - local) * 0.7)), lineWidth: 1.4)
            }

        case .webShot(let fromLeading):
            // A web-line zips from the screen's top corner to the island, then splats.
            let from = CGPoint(x: fromLeading ? 0 : size.width, y: 0)
            // It catches the island's upper shoulder, clear of the footer's controls.
            let target = CGPoint(x: fromLeading ? I.minX + 18 : I.maxX - 18, y: I.minY + min(44, I.height * 0.4))
            let shoot = easeOut(min(t / 0.35, 1))
            let end = CGPoint(x: from.x + (target.x - from.x) * shoot, y: from.y + (target.y - from.y) * shoot)
            var line = Path(); line.move(to: from); line.addLine(to: end)
            // A dark under-stroke so the line reads over a light wallpaper as well as a dark one.
            ctx.stroke(line, with: .color(.black.opacity(0.35 * env)), lineWidth: 3)
            ctx.stroke(line, with: .color(.white.opacity(0.95 * env)), lineWidth: 1.4)
            if t > 0.35 {
                let k = easeOut((t - 0.35) / 0.65)
                var splat = Path()
                for i in 0..<8 {
                    let a = Double.pi * 2 * Double(i) / 8
                    splat.move(to: target); splat.addLine(to: CGPoint(x: target.x + cos(a) * 14 * k, y: target.y + sin(a) * 14 * k))
                }
                for r in [6.0, 11.0] { splat.addEllipse(in: CGRect(x: target.x - r * k, y: target.y - r * k, width: r * 2 * k, height: r * 2 * k)) }
                ctx.stroke(splat, with: .color(.white.opacity(0.85 * (1 - k * 0.7) * env)), lineWidth: 0.9)
            }

        case .searchSweep:
            // A searchlight beam swings across beneath the island and lights its lower edge.
            let angle = -0.5 + easeInOut(t) * 1.0
            let origin = CGPoint(x: I.midX, y: size.height)
            let tip = CGPoint(x: origin.x + sin(angle) * size.height * 1.2, y: I.maxY)
            var cone = Path()
            cone.move(to: CGPoint(x: origin.x - 8, y: origin.y)); cone.addLine(to: CGPoint(x: origin.x + 8, y: origin.y))
            cone.addLine(to: CGPoint(x: tip.x + 70, y: tip.y)); cone.addLine(to: CGPoint(x: tip.x - 70, y: tip.y)); cone.closeSubpath()
            ctx.fill(cone, with: .linearGradient(Gradient(colors: [Color(hex: "#FFE27A").opacity(0.0), Color(hex: "#FFE27A").opacity(0.22 * env)]),
                                                 startPoint: origin, endPoint: tip))
            ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 60, y: tip.y - 10, width: 120, height: 20)),
                     with: .radialGradient(Gradient(colors: [Color(hex: "#FFF2B0").opacity(0.7 * env), .clear]), center: tip, startRadius: 0, endRadius: 60))

        case .streak:
            // A red-and-blue streak flies past just beneath the island.
            let x = -200 + easeInOut(t) * (size.width + 400)
            let y = I.maxY + 16
            let rect = CGRect(x: x - 180, y: y - 3, width: 180, height: 6)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 3),
                     with: .linearGradient(Gradient(colors: [Color(hex: "#C8161F").opacity(0), Color(hex: "#C8161F").opacity(0.8), Color(hex: "#2C63E8")]),
                                           startPoint: CGPoint(x: rect.minX, y: y), endPoint: CGPoint(x: rect.maxX, y: y)))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(Color(hex: "#FFD43B")))

        case .repulsor:
            let c = CGPoint(x: I.minX + 22, y: I.minY + 20)
            let k = easeOut(t)
            for (i, r) in [40.0, 80.0, 130.0].enumerated() {
                let rr = CGFloat(k * r)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                           with: .color(Color(hex: "#63E6FF").opacity((1 - k) * (0.9 - Double(i) * 0.2))), lineWidth: 2)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28)),
                     with: .radialGradient(Gradient(colors: [.white.opacity(1 - k), Color(hex: "#63E6FF").opacity(0)]), center: c, startRadius: 0, endRadius: 14))

        case .scanLine:
            let y = I.minY + CGFloat(easeInOut(t)) * I.height
            ctx.fill(Path(CGRect(x: I.minX + 8, y: y, width: I.width - 16, height: 1.5)), with: .color(Color(hex: "#63E6FF").opacity(0.8 * env)))
            ctx.fill(Path(CGRect(x: I.minX + 8, y: y - 14, width: I.width - 16, height: 14)),
                     with: .linearGradient(Gradient(colors: [Color(hex: "#63E6FF").opacity(0), Color(hex: "#63E6FF").opacity(0.15 * env)]),
                                           startPoint: CGPoint(x: 0, y: y - 14), endPoint: CGPoint(x: 0, y: y)))

        case .lightning:
            // A strike down the trailing side, and a flash.
            let flash = t < 0.15 ? t / 0.15 : max(0, 1 - (t - 0.15) / 0.35)
            ctx.fill(Path(roundedRect: I, cornerRadius: 14), with: .color(.white.opacity(0.18 * flash)))
            var bolt = Path()
            let x0 = I.maxX - 50
            let pts: [(CGFloat, CGFloat)] = [(x0, 0), (x0 - 16, I.maxY * 0.35), (x0 + 4, I.maxY * 0.42), (x0 - 20, I.maxY * 0.8), (x0 - 2, I.maxY * 0.84), (x0 - 26, I.maxY + 24)]
            bolt.move(to: CGPoint(x: pts[0].0, y: pts[0].1)); pts.dropFirst().forEach { bolt.addLine(to: CGPoint(x: $0.0, y: $0.1)) }
            ctx.stroke(bolt, with: .color(.black.opacity(0.3 * flash)), lineWidth: 4)
            ctx.stroke(bolt, with: .color(Color(hex: "#9FD3FF").opacity(0.4 * flash)), lineWidth: 8)
            ctx.stroke(bolt, with: .color(.white.opacity(flash)), lineWidth: 2)

        case .gems:
            // Six gems along the lower edge light one after another.
            for (i, c) in gemColours.enumerated() {
                let on = min(max((t * 1.4 - Double(i) * 0.1) / 0.2, 0), 1) * env
                // Beneath the island, so they never cover its content.
                let p = CGPoint(x: I.midX + (CGFloat(i) - 2.5) * 16, y: I.maxY + 11)
                var gem = Path()
                gem.move(to: CGPoint(x: p.x, y: p.y - 5)); gem.addLine(to: CGPoint(x: p.x + 4, y: p.y))
                gem.addLine(to: CGPoint(x: p.x, y: p.y + 5)); gem.addLine(to: CGPoint(x: p.x - 4, y: p.y)); gem.closeSubpath()
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)),
                         with: .radialGradient(Gradient(colors: [c.opacity(0.6 * on), .clear]), center: p, startRadius: 0, endRadius: 14))
                ctx.fill(gem, with: .color(c.opacity(0.35 + 0.65 * on)))
            }

        case .dust:
            // The island's edge drifts away as dust.
            for i in 0..<70 {
                let start = CGPoint(x: I.minX + CGFloat(n(i, 11)) * I.width, y: I.maxY - CGFloat(n(i, 12)) * 10)
                let drift = easeOut(t)
                let p = CGPoint(x: start.x + CGFloat(drift * (30 + n(i, 13) * 60)), y: start.y - CGFloat(drift * (10 + n(i, 14) * 40)))
                let r = CGFloat(0.8 + n(i, 15) * 1.6)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(Color(hex: "#B8A07A").opacity((1 - t) * 0.8)))
            }

        case .petals(let colors):
            // Blossom petals drift down across the island.
            for i in 0..<22 {
                let x = I.minX - 20 + CGFloat(n(i, 16)) * (I.width + 40) + CGFloat(sin(t * 6 + Double(i))) * 10
                let y = I.minY - 20 + CGFloat(easeInOut(min(t * (0.8 + n(i, 17) * 0.4), 1))) * (I.height + 40)
                var petal = ctx
                petal.translateBy(x: x, y: y)
                petal.rotate(by: .radians(t * 4 + Double(i)))
                petal.fill(Path(ellipseIn: CGRect(x: -4, y: -2.2, width: 8, height: 4.4)), with: .color(colors[i % colors.count].opacity(0.9 * env)))
            }

        case .slash(let colour):
            // One bright sword stroke across the island, with an afterglow.
            let k = easeOut(min(t / 0.4, 1))
            let a = CGPoint(x: I.minX + 20, y: I.maxY - 10), b = CGPoint(x: I.maxX - 20, y: I.minY + 18)
            let end = CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            var stroke = Path(); stroke.move(to: a); stroke.addLine(to: end)
            let fade = t < 0.4 ? 1 : 1 - (t - 0.4) / 0.6
            ctx.stroke(stroke, with: .color(colour.opacity(0.35 * fade)), lineWidth: 8)
            ctx.stroke(stroke, with: .color(.white.opacity(fade)), lineWidth: 1.6)

        case .lightsticks(let colour):
            // A crowd's light-sticks wave in a ripple beneath the island.
            for i in 0..<28 {
                let x = I.minX - 40 + CGFloat(i) / 27 * (I.width + 80)
                let wave = sin(t * 14 - Double(i) * 0.5)
                let base = CGPoint(x: x, y: I.maxY + 34)
                let tip = CGPoint(x: x + CGFloat(wave) * 6, y: base.y - 16)
                var stick = Path(); stick.move(to: base); stick.addLine(to: tip)
                ctx.stroke(stick, with: .color(.black.opacity(0.3 * env)), lineWidth: 3.5)
                ctx.stroke(stick, with: .color(colour.opacity(0.5 * env)), lineWidth: 2)
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 4, y: tip.y - 4, width: 8, height: 8)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(env), colour.opacity(0)]), center: tip, startRadius: 0, endRadius: 6))
            }

        case .shimmer:
            // A soft band of light passes across the island once, like light over glass.
            let x = I.minX - 80 + CGFloat(easeInOut(t)) * (I.width + 160)
            var band = ctx
            band.clip(to: Path(roundedRect: I, cornerRadius: 16))
            band.fill(Path(CGRect(x: x - 60, y: I.minY, width: 120, height: I.height)),
                      with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.18 * env), .clear]),
                                            startPoint: CGPoint(x: x - 60, y: 0), endPoint: CGPoint(x: x + 60, y: 0)))

        case .aura(let colour):
            // A flickering aura flares around the island's rim.
            for k in 0..<3 {
                let inset = CGFloat(-2 - Double(k) * 3 - sin(t * 30 + Double(k)) * 1.5)
                ctx.stroke(Path(roundedRect: I.insetBy(dx: inset, dy: inset), cornerRadius: 16),
                           with: .color(colour.opacity((0.55 - Double(k) * 0.15) * env)), lineWidth: 2)
            }
        }
    }
}
