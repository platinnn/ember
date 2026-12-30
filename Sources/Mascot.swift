import AppKit

/// The mascot, built from plain rectangles on a 16 x 10 grid so it stays pixel-sharp.
/// Loops run on the render server, so a typing mascot costs the app no CPU.
final class Mascot: CALayer {
    enum Mood: Equatable { case asleep, awake, typing(speed: Int), walking, waving }
    enum Heat { case cool, warm, hot }

    private var px: CGFloat = 2
    private let figure = CALayer(), body = CALayer(), eyes = CALayer(), keyboard = CALayer(), drop = CALayer()
    private let armL = CALayer(), armR = CALayer(), snore = Label(roundedFont(9, .bold))
    private var legs: [CALayer] = [], lids: [CALayer] = [], keys: [CALayer] = []
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static let knock = 2.4                      // seconds between double knocks
    private(set) var mood = Mood.asleep
    private(set) var heat = Heat.cool
    var gaze: CGFloat = 0 { didSet { if gaze != oldValue { look() } } }     // -1 left, 0 ahead, 1 right

    /// `position` is the point between its feet.
    func setUp(px: CGFloat) {
        self.px = px
        bounds = CGRect(x: 0, y: 0, width: 16 * px, height: 10 * px); anchorPoint = CGPoint(x: 0.5, y: 0)
        figure.frame = bounds; figure.anchorPoint = CGPoint(x: 0.5, y: 0); figure.position = CGPoint(x: 8 * px, y: 0)
        addSublayer(figure)
        legs = [3, 5, 10, 12].map { block($0, 0, 1, 2.5, in: figure) }
        place(armL, 0, 4, 2.5, 2, in: figure); place(armR, 13.5, 4, 2.5, 2, in: figure)
        place(body, 2, 2, 12, 8, in: figure)
        eyes.frame = figure.bounds; figure.addSublayer(eyes)
        lids = [4, 11].map { block($0, 6, 1, 2, in: eyes) }
        lids.forEach { $0.backgroundColor = .black }
        wardrobe()

        place(keyboard, 1.5, 0, 13, 2, in: self); keyboard.backgroundColor = Palette.p3(0.42, 0.43, 0.47).cgColor
        keyboard.cornerRadius = px * 0.4
        keys = (0..<5).map { i in
            let k = block(1 + CGFloat(i) * 2.4, 0.75, 1.4, 0.7, in: keyboard)
            k.backgroundColor = Palette.p3(0.86, 0.88, 0.93).cgColor; return k
        }
        place(drop, 14.6, 7, 1.2, 1.8, in: self); drop.cornerRadius = px * 0.6
        drop.backgroundColor = Palette.p3(0.42, 0.78, 1).cgColor; drop.opacity = 0
        snore.set("z", Palette.dim, x: 15 * px); snore.opacity = 0; addSublayer(snore)
        paint(); apply()
    }

    /// What he has on: see Eggs.swift.
    private let hatBox = CALayer(), shadesBox = CALayer()
    var hat: Hat? { didSet { if hat != oldValue { quietly(dress) } } }
    var shades = false { didSet { if shades != oldValue { animated(0.2) { shadesBox.opacity = shades ? 1 : 0; shadesBox.transform = CATransform3DMakeTranslation(0, shades ? 0 : 5 * px, 0) } } } }
    private func dress() {
        hatBox.sublayers?.forEach { $0.removeFromSuperlayer() }
        for (x, y, w, h, c) in hat?.pixels ?? [] { block(x, y, w, h, in: hatBox).backgroundColor = c.cgColor }
    }
    private func wardrobe() {
        for l in [shadesBox, hatBox] { l.frame = figure.bounds; figure.addSublayer(l) }
        for (x, y, w, h) in [(2.5, 7.4, 11, 0.8), (3, 5.4, 3.8, 2.4), (9.2, 5.4, 3.8, 2.4)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] { block(x, y, w, h, in: shadesBox).backgroundColor = .black }
        for x in [3.6, 9.8] as [CGFloat] { block(x, 6.7, 1, 0.6, in: shadesBox).backgroundColor = CGColor(gray: 1, alpha: 0.85) }
        shadesBox.opacity = 0; shadesBox.transform = CATransform3DMakeTranslation(0, 5 * px, 0); dress()
    }

    private func place(_ l: CALayer, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, in p: CALayer) {
        l.frame = CGRect(x: x * px, y: y * px, width: w * px, height: h * px); p.addSublayer(l)
    }
    private func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, in p: CALayer) -> CALayer {
        let l = CALayer(); place(l, x, y, w, h, in: p); return l
    }

    func set(_ m: Mood) { if m != mood { mood = m; quietly(apply) } }
    func set(_ h: Heat) { if h != heat { heat = h; animated(0.6, paint); quietly(sweat) } }

    private func paint() {
        let c: NSColor = heat == .hot ? Palette.p3(1, 0.36, 0.20) : heat == .warm ? Palette.p3(0.97, 0.48, 0.32) : Palette.p3(0.87, 0.49, 0.36)
        for l in legs + [armL, armR, body] { l.backgroundColor = c.cgColor }
        figure.shadowColor = Palette.p3(1, 0.45, 0.15).cgColor; figure.shadowOffset = .zero
        figure.shadowRadius = 5; figure.shadowOpacity = heat == .hot ? 0.95 : 0
    }

    private func loop(_ l: CALayer, _ key: String, _ v: [CGFloat], _ t: Double, times: [NSNumber]? = nil, stepped: Bool = false, offset: Double = 0) {
        guard !calm else { return }
        let a = CAKeyframeAnimation(keyPath: key); a.values = v; a.keyTimes = times; a.duration = t; a.repeatCount = .infinity
        a.calculationMode = stepped ? .discrete : .linear; a.timeOffset = offset
        l.add(a, forKey: key)
    }

    private func apply() {
        for l in [figure, body, armL, armR, eyes, snore, drop] + legs + lids + keys { l.removeAllAnimations() }
        let typing: Bool = { if case .typing = mood { return true }; return false }()
        keyboard.opacity = typing ? 1 : 0; snore.opacity = 0
        let shut = mood == .asleep
        for l in lids { l.bounds.size.height = shut ? px * 0.7 : px * 2 }
        // Reaching down for the keys, or resting at its sides.
        for a in [armL, armR] { a.position.y = (typing ? 3.4 : 5) * px }
        look()

        switch mood {
        case .asleep:
            loop(figure, "transform.scale.y", [1, 0.93, 1], 3.8)
            loop(snore, "transform.translation.y", [-3, 6], 3.8); loop(snore, "opacity", [0, 0.9, 0], 3.8)
        case .awake: break
        case .typing(let speed):
            let t = max(0.2, 0.52 / (1 + 0.35 * Double(speed - 1)))
            loop(armL, "transform.translation.y", [0, px * 1.5], t, stepped: true)
            loop(armR, "transform.translation.y", [px * 1.5, 0], t, stepped: true)
            loop(figure, "transform.translation.y", [0, px * 0.5], t, stepped: true)
            for (i, k) in keys.enumerated() { loop(k, "opacity", [1, 0.35, 0.8, 0.35, 0.35], t * 2.5, stepped: true, offset: t * 0.5 * Double((i * 3) % 5)) }
        case .waving:                           // one arm up and swinging, leaning in to knock twice
            armR.position.y = 9 * px
            loop(armR, "transform.translation.x", [0, px, 0, px * -0.5], 0.5, stepped: true)
            loop(armR, "transform.translation.y", [0, px * 0.5, px, px * 0.5], 0.5, stepped: true)
            loop(figure, "transform.scale", [1, 1.16, 1, 1.16, 1, 1], Self.knock, times: [0, 0.05, 0.11, 0.16, 0.23, 1])
        case .walking:
            for (i, l) in legs.enumerated() { loop(l, "transform.translation.y", i % 2 == 0 ? [0, px] : [px, 0], 0.3, stepped: true) }
            loop(figure, "transform.translation.y", [0, px * 0.5], 0.3, stepped: true)
        }
        if !shut { for l in lids { loop(l, "transform.scale.y", [1, 0.15, 1, 1], 4.4, times: [0, 0.02, 0.05, 1]) } }
        sweat()
    }

    private func sweat() {
        drop.removeAllAnimations(); body.removeAnimation(forKey: "opacity")
        guard heat != .cool, mood != .asleep else { return }
        let t = heat == .hot ? 0.7 : 1.4
        loop(drop, "transform.translation.y", [0, -px * 4], t); loop(drop, "opacity", [0, 1, 1, 0], t)
        if heat == .hot { loop(body, "opacity", [1, 0.78, 1], 0.6) }
    }

    private func look() { animated(0.12) { eyes.transform = CATransform3DMakeTranslation(gaze * px * 1.5, 0, 0) } }

    // MARK: One-off reactions

    func hop(_ height: CGFloat = 4, times: Int = 1) {
        guard !calm else { return }
        let a = CAKeyframeAnimation(keyPath: "position.y"), y = position.y
        a.values = [y] + (0..<times).flatMap { _ in [y + height, y] }
        a.timingFunctions = (0..<times * 2).map { CAMediaTimingFunction(name: $0 % 2 == 0 ? .easeOut : .easeIn) }
        a.duration = 0.3 * Double(times); add(a, forKey: "hop")
    }

    /// Once round, about his middle.
    func somersault() {
        guard !calm else { return }
        hop(5)
        let a = CAKeyframeAnimation(keyPath: "transform"), mid = 5 * px
        a.values = (0...24).map { i -> CATransform3D in
            let r = CATransform3DMakeRotation(-CGFloat(i) / 24 * 2 * .pi, 0, 0, 1)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(0, -mid, 0), r), CATransform3DMakeTranslation(0, mid, 0))
        }
        a.duration = 0.55; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.3, 1); add(a, forKey: "somersault")
    }

    /// Arms up and three jumps.
    func celebrate() {
        hop(5, times: 3)
        for a in [armL, armR] {
            let up = CAKeyframeAnimation(keyPath: "transform.translation.y")
            up.values = [px * 4, px * 3, px * 4, px * 3, px * 4, px * 3]; up.calculationMode = .discrete
            up.duration = 1.1; a.add(up, forKey: "cheer")
        }
    }
}
