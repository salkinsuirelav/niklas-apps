// DreamArt.swift – alles Gezeichnete im Horizont: Sonnenaufgang im Kopf, Poster-Motive, Fotos, Stempel, Konfetti

import SwiftUI

// MARK: - Kopfbild: Die Sonne steigt mit jedem erlebten Wunsch

struct HorizonHero: View {
    let done: Int
    let total: Int
    let year: Int
    @Environment(\.colorScheme) private var scheme
    @State private var shown = 0.0       // startet am Wasser und steigt beim Öffnen auf den aktuellen Stand

    #if os(macOS)
    static let height: CGFloat = 210
    #else
    static let height: CGFloat = 180
    #endif

    var body: some View {
        let goal = total == 0 ? 0 : Double(done) / Double(total)
        let ink = scheme == .dark ? Color.white : Color(hex: "#1c2b45")
        HorizonScene(progress: shown, dark: scheme == .dark)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(year)).font(.system(size: 44, weight: .bold)).kerning(-1)
                    Text(total == 0 ? "Was willst du erleben?" : "\(done) von \(total) erlebt")
                        .font(.system(size: 14, weight: .medium)).opacity(0.75)
                }
                .foregroundStyle(ink)
                .padding(16)
            }
            .frame(height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .onAppear {
                withAnimation(.easeOut(duration: 1.4)) { shown = goal }
            }
            .onChange(of: goal) { _, g in withAnimation(.easeInOut(duration: 1.6)) { shown = g } }
            .accessibilityElement(children: .combine)
    }
}

/// Himmel, Sonne, Meer und die Soul-Qualle. progress 0 = Sonne schaut gerade über das Wasser, 1 = steht hoch.
struct HorizonScene: View, Animatable {
    var progress: Double
    let dark: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let horizon = h * 0.70
            let full = Path(CGRect(origin: .zero, size: size))

            // Himmel in den Farben des Glas-Hintergrunds
            let sky = dark ? ["#0e1424", "#1e3a5f", "#5b2a55", "#b0592a"] : ["#8fd3f4", "#c5d6f2", "#f7c6d9", "#fbd38d"]
            ctx.fill(full, with: .linearGradient(Gradient(colors: sky.map { Color(hex: $0) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

            if dark {
                for i in 0..<46 {
                    let x: CGFloat = CGFloat((i * 73 + 19) % 101) / 101 * w
                    let y: CGFloat = CGFloat((i * 37 + 11) % 97) / 97 * horizon * 0.72
                    let r: CGFloat = i % 5 == 0 ? 1.3 : 0.7
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(i % 3 == 0 ? 0.8 : 0.4)))
                }
            } else {
                cloud(ctx, x: w * 0.42, y: h * 0.20, s: 1.0)
                cloud(ctx, x: w * 0.90, y: h * 0.32, s: 0.75)
            }

            // Sonne mit Schein
            let r = h * 0.17
            let climb: CGFloat = (horizon - r * 1.75) * CGFloat(min(1, max(0, progress)))
            let sun = CGPoint(x: w * 0.66, y: horizon - r * 0.15 - climb)
            let glow = r * 3.4
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - glow, y: sun.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [Color(hex: "#ffe9b0").opacity(dark ? 0.45 : 0.85), Color(hex: "#ffd28a").opacity(0)]),
                                           center: sun, startRadius: r * 0.6, endRadius: glow))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2)),
                     with: .linearGradient(Gradient(colors: [Color(hex: "#fff3c9"), Color(hex: "#ffb457")]),
                                           startPoint: CGPoint(x: 0, y: sun.y - r), endPoint: CGPoint(x: 0, y: sun.y + r)))

            // Meer: Grundfläche + drei Wellen, nach vorne dunkler
            let sea = dark ? ["#24456b", "#1b3553", "#14273f", "#0d1a2c"] : ["#7cc0de", "#5aa9cf", "#3f8fbb", "#2c76a3"]
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)), with: .color(Color(hex: sea[0])))
            for i in 0..<7 {      // Spiegelung der Sonne
                let y = horizon + 4 + CGFloat(i) * (h - horizon) / 8
                let half = r * (1.05 - CGFloat(i) * 0.12) * (i % 2 == 0 ? 1 : 0.7)
                ctx.fill(Path(roundedRect: CGRect(x: sun.x - half, y: y, width: half * 2, height: 2.5), cornerRadius: 1.25),
                         with: .color(Color(hex: "#ffe2a6").opacity(dark ? 0.55 : 0.8)))
            }
            for k in 1..<4 {
                let y0 = horizon + (h - horizon) * (0.12 + CGFloat(k) * 0.2)
                ctx.fill(wave(w: w, h: h, y: y0, amp: 2 + CGFloat(k), length: 90 + CGFloat(k) * 34, shift: CGFloat(k) * 41),
                         with: .color(Color(hex: sea[k]).opacity(0.8)))
            }
            jelly(ctx, at: CGPoint(x: w * 0.88, y: horizon + (h - horizon) * 0.24), s: h / 200)
        }
    }

    func wave(w: CGFloat, h: CGFloat, y: CGFloat, amp: CGFloat, length: CGFloat, shift: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x: CGFloat = 0
        while x <= w + 4 {
            let phase: Double = Double((x + shift) / length) * 2 * Double.pi
            p.addLine(to: CGPoint(x: x, y: y + CGFloat(sin(phase)) * amp))
            x += 4
        }
        p.addLine(to: CGPoint(x: w + 4, y: h))
        p.closeSubpath()
        return p
    }

    func cloud(_ ctx: GraphicsContext, x: CGFloat, y: CGFloat, s: CGFloat) {
        for (dx, dy, cw) in [(-26.0, 0.0, 60.0), (-8.0, -8.0, 44.0), (4.0, 7.0, 52.0)] {
            let r = CGRect(x: x + dx * s, y: y + dy * s, width: cw * s, height: 11 * s)
            ctx.fill(Path(roundedRect: r, cornerRadius: 5.5 * s), with: .color(.white.opacity(0.55)))
        }
    }

    /// Die Qualle aus dem App-Icon, schwimmt vorne im Wasser
    func jelly(_ ctx: GraphicsContext, at c: CGPoint, s: CGFloat) {
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .degrees(10))
        g.scaleBy(x: s, y: s)
        let body = Color(hex: "#f3f1ea"), ink = Color(hex: "#1f1f22")
        for i in 0..<3 {
            let x = -9 + CGFloat(i) * 9
            var t = Path()
            t.move(to: CGPoint(x: x, y: 8))
            t.addCurve(to: CGPoint(x: x + 2, y: 34), control1: CGPoint(x: x - 6, y: 17), control2: CGPoint(x: x + 8, y: 24))
            g.stroke(t, with: .color(body), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        var dome = Path()
        dome.move(to: CGPoint(x: -19, y: 10))
        dome.addCurve(to: CGPoint(x: 19, y: 10), control1: CGPoint(x: -20, y: -22), control2: CGPoint(x: 20, y: -22))
        dome.addQuadCurve(to: CGPoint(x: 6, y: 10), control: CGPoint(x: 12, y: 15))
        dome.addQuadCurve(to: CGPoint(x: -6, y: 10), control: CGPoint(x: 0, y: 15))
        dome.addQuadCurve(to: CGPoint(x: -19, y: 10), control: CGPoint(x: -12, y: 15))
        g.fill(dome, with: .color(body))
        for x in [-6.0, 6.0] {
            var eye = Path()
            eye.move(to: CGPoint(x: x - 3, y: 1))
            eye.addQuadCurve(to: CGPoint(x: x + 3, y: 1), control: CGPoint(x: x, y: 5))
            g.stroke(eye, with: .color(ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }
}

// MARK: - Motiv für Wünsche ohne Foto

/// Kleine Landschaft in den Farben der Kategorie mit großem Symbol oder Emoji
struct DreamCover: View {
    let category: DreamCategory
    var emoji: String = ""

    var body: some View {
        let c = category.palette
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, side = min(w, h)
            ZStack {
                LinearGradient(colors: [Color(hex: c.0), Color(hex: c.1)], startPoint: .top, endPoint: .bottom)
                Circle().fill(.white.opacity(0.22)).frame(width: side * 0.78, height: side * 0.78).position(x: w * 0.5, y: h * 0.38)
                Circle().fill(.white.opacity(0.20)).frame(width: side * 0.56, height: side * 0.56).position(x: w * 0.5, y: h * 0.38)
                HillShape(left: 0.62, mid: 0.74, right: 0.58).fill(Color(hex: c.2).opacity(0.35))
                HillShape(left: 0.80, mid: 0.66, right: 0.80).fill(Color(hex: c.2).opacity(0.65))
                Group {
                    if emoji.isEmpty {
                        Image(systemName: category.symbol).font(.system(size: side * 0.27, weight: .semibold)).foregroundStyle(.white)
                    } else {
                        Text(emoji).font(.system(size: side * 0.34))
                    }
                }
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                .position(x: w * 0.5, y: h * 0.38)
            }
        }
    }
}

/// Weicher Hügel: Höhen links/Mitte/rechts als Anteil von oben
nonisolated struct HillShape: Shape {
    let left: CGFloat, mid: CGFloat, right: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * left))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * right),
                   control1: CGPoint(x: r.minX + r.width * 0.35, y: r.minY + r.height * mid),
                   control2: CGPoint(x: r.minX + r.width * 0.65, y: r.minY + r.height * mid))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Bildfläche eines Eintrags (Foto, Satz oder Motiv)

struct DreamPicture: View {
    let dream: Dream
    /// Gerade gewähltes, noch nicht gespeichertes Foto (nur im Editor)
    var fresh: CGImage? = nil
    @State private var loaded: CGImage?

    var body: some View {
        let img = fresh ?? dream.photo.flatMap { p in loaded ?? DreamPhotos.memory.object(forKey: p.id as NSString) }
        Color.clear
            .overlay {
                if let img {
                    Image(decorative: img, scale: 1).resizable().interpolation(.high).scaledToFill()
                } else if dream.isQuote {
                    LinearGradient(colors: DreamGradient.colors(dream.colorIndex), startPoint: .topLeading, endPoint: .bottomTrailing)
                } else if dream.isWish {
                    DreamCover(category: dream.cat, emoji: dream.emoji)
                } else {
                    ZStack {
                        Theme.field
                        Image(systemName: "photo").font(.system(size: 22)).foregroundStyle(.secondary)
                    }
                }
            }
            .clipped()
            .task(id: dream.photo?.id) {
                loaded = nil
                guard let p = dream.photo else { return }
                loaded = await DreamPhotos.image(p)
            }
    }
}

/// Schatten von unten, damit weiße Schrift auf jedem Foto lesbar ist
struct CaptionShade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.35), .init(color: .black.opacity(0.68), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// Stempel auf erlebten Wünschen
struct DoneStamp: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
            Text("ERLEBT").font(.system(size: 11, weight: .heavy)).kerning(1)
        }
        .foregroundStyle(Color(hex: "#1f1f22"))
        .padding(.horizontal, 9).frame(height: 24)
        .background(Color(hex: "#ffd36b"), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .rotationEffect(.degrees(-5))
        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }
}

// MARK: - Konfetti, wenn ein Wunsch erlebt ist

struct Confetti: View {
    let start: Date
    static let duration: Double = 2.6
    static let colors = ["#0090ff", "#f76b15", "#e2a336", "#30a46c", "#d6409f", "#6e56cf"]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSince(start)
                guard t >= 0, t < Self.duration else { return }
                for i in 0..<90 {
                    let a = Double((i * 137) % 360) * .pi / 180
                    let speed = 180 + Double((i * 53) % 260)
                    let dx: Double = cos(a) * speed * t * 0.9
                    let rise: Double = sin(a) * speed * t - 170 * t      // erst hoch …
                    let fall: Double = 260 * t * t                       // … dann fallen
                    let x: CGFloat = size.width / 2 + CGFloat(dx)
                    let y: CGFloat = size.height * 0.4 + CGFloat(rise + fall)
                    var g = ctx
                    g.translateBy(x: x, y: y)
                    g.rotate(by: .degrees(Double(i * 40) + t * 320))
                    g.opacity = max(0, 1 - t / Self.duration)
                    g.fill(Path(roundedRect: CGRect(x: -4, y: -2.5, width: 8, height: 5), cornerRadius: 1.5),
                           with: .color(Color(hex: Self.colors[i % Self.colors.count])))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
