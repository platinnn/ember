import AppKit

/// The look of the strip is written down in DESIGN.md. Each colour has one job. Orange: Claude. Blue: Claude is waiting on you. Green, amber, red:
/// whether a limit will last. Meetings wear their calendar's colour; controls are white.
enum Palette {
    static func p3(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(displayP3Red: r, green: g, blue: b, alpha: a)
    }
    static let ember = p3(1.0, 0.50, 0.29)
    static let text = p3(1, 1, 1, 0.96)
    static let signal = p3(0.42, 0.76, 1)       // only ever means "Claude is waiting on you"
    static let good = p3(0.36, 0.86, 0.56), caution = p3(1, 0.80, 0.26), danger = p3(1, 0.30, 0.27)
    static let dim = p3(1, 1, 1, 0.58), key = p3(1, 1, 1, 0.14)        // key: the face of everything you can press
    static let faint = p3(1, 1, 1, 0.20), track = p3(1, 1, 1, 0.36)    // track: 3:1 on black, the accessibility floor

    /// Cool coal to white-hot: the OLED's black does the work, so quiet hours nearly vanish.
    static func heat(_ t: CGFloat) -> CGColor {
        let stops: [(CGFloat, CGFloat, CGFloat)] = [(0.46, 0.15, 0.09), (0.86, 0.32, 0.16), (1.0, 0.50, 0.29), (1.0, 0.80, 0.56)]
        let x = max(0, min(1, t)) * CGFloat(stops.count - 1), i = min(Int(x), stops.count - 2), f = x - CGFloat(i)
        let a = stops[i], b = stops[i + 1]
        return p3(a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f).cgColor
    }
}

func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let d = (base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor).addingAttributes([
        .featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]]])
    return NSFont(descriptor: d, size: size) ?? base
}

func quietly(_ body: () -> Void) {
    CATransaction.begin(); CATransaction.setDisableActions(true); body(); CATransaction.commit()
}
/// The strip's motion. What moves at all follows Emil Kowalski's rules: nothing under a moving
/// finger is animated, what you set off takes under 0.3 s, leaving is quicker than arriving, and
/// things open from where you touched. The curve and timings are the ones from transitions.dev.
/// The handle of an open slider: a line across the strip, with the number in a grip on it. It lies
/// on top of the bars. While a finger holds it, the grip fills the strip's height.
final class Handle: CALayer {
    static let grip = CGSize(width: 40, height: 20)
    private let line = CALayer(), knob = CALayer(), number = Label(roundedFont(14, .bold)); private var said = ""
    override init() {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: Self.grip.width, height: Cap.height); anchorPoint = CGPoint(x: 0.5, y: 0)
        line.frame = CGRect(x: Self.grip.width / 2 - 1.5, y: 0, width: 3, height: Cap.height); line.cornerRadius = 1.5
        knob.position = CGPoint(x: Self.grip.width / 2, y: Cap.height / 2); knob.cornerRadius = Cap.radius; knob.cornerCurve = .continuous
        for l in [line, knob, number] { addSublayer(l) }
        hold(false)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    func hold(_ on: Bool) { knob.bounds.size = on ? CGSize(width: Self.grip.width + 4, height: Cap.height) : Self.grip }
    func set(_ t: String, off: Bool) {
        let c = (off ? Palette.p3(0.55, 0.55, 0.55) : Palette.p3(0.96, 0.96, 0.96)).cgColor; line.backgroundColor = c; knob.backgroundColor = c
        guard t != said else { return }
        said = t
        quietly {
            number.set(t, .black, x: 0)
            number.frame.origin = CGPoint(x: (Self.grip.width - number.textWidth) / 2, y: number.frame.origin.y + Cap.height / 2 - 15)
        }
    }
}

enum Motion {
    static let press = 0.08, release = 0.15, swap = 0.15, leave = 0.15, enter = 0.22, open = 0.25, resize = 0.3, meter = 0.4
    static let curve = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
/// With Reduce Motion on, everything lands where it was going at once.
func animated(_ duration: Double, _ body: () -> Void) {
    guard !Motion.calm else { return quietly(body) }
    CATransaction.begin(); CATransaction.setDisableActions(false); CATransaction.setAnimationDuration(duration)
    CATransaction.setAnimationTimingFunction(Motion.curve)
    body(); CATransaction.commit()
}

/// One line of text, vertically centred on the strip by cap height.
final class Label: CATextLayer {
    private var face = NSFont.systemFont(ofSize: 13)
    private(set) var textWidth: CGFloat = 0
    var ascent: CGFloat { face.ascender }
    convenience init(_ font: NSFont) {
        self.init(); face = font; contentsScale = 2
    }
    /// Text swaps cleanly instead of cross-fading into a smear; opacity still animates.
    override func action(forKey key: String) -> CAAction? { key == "opacity" ? super.action(forKey: key) : nil }

    /// Names and titles come from other people and programs: no control or text-direction
    /// characters, and never more than could fit. Trimming a very long one would freeze the strip.
    static func clean(_ s: String) -> String {
        let odd: Set<UInt32> = [0x61C, 0x200E, 0x200F, 0x2028, 0x2029]
        return String(String.UnicodeScalarView(s.unicodeScalars.prefix(300).filter {
            $0.properties.generalCategory != .control && !odd.contains($0.value) && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value)
        }))
    }

    func set(_ raw: String, _ color: NSColor, x: CGFloat, maxWidth: CGFloat = 400, middle: Bool = false) {
        let s = Self.clean(raw)
        // Trimmed by hand: CATextLayer's own truncation draws nothing at all on the Touch Bar.
        func styled(_ t: String) -> NSAttributedString { NSAttributedString(string: t, attributes: [.font: face, .foregroundColor: color]) }
        var a = styled(s), kept = s
        while a.size().width + 1 > maxWidth, !kept.isEmpty {
            if middle {             // "Checkout w…· review": both ends survive, so similar names stay apart
                kept.remove(at: kept.index(kept.startIndex, offsetBy: kept.count / 2))
                let half = kept.index(kept.startIndex, offsetBy: kept.count / 2)
                a = styled(kept[..<half].trimmingCharacters(in: .whitespaces) + "…" + kept[half...].trimmingCharacters(in: .whitespaces))
            } else { kept.removeLast(); a = styled(kept.trimmingCharacters(in: .whitespaces) + "…") }
        }
        textWidth = ceil(a.size().width) + 1
        string = a
        let desc = -face.descender
        frame = CGRect(x: x, y: 15 - face.capHeight / 2 - desc, width: textWidth, height: face.ascender + desc + 1)
    }
}

extension Label {
    /// New words rise into place, so a change is noticed without being watched.
    func rise() {
        guard !Motion.calm else { return }
        for (key, from, to) in [("opacity", 0.0, 1.0), ("transform.translation.y", -4, 0)] {
            let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.toValue = to
            a.duration = Motion.swap; a.timingFunction = Motion.curve; add(a, forKey: "rise " + key)
        }
    }
    /// Sits the text on the chart's floor instead of the middle of the strip.
    func drop(to y: CGFloat) { frame.origin.y = y - (frame.height - 1 - ascent) }
}

/// Odometer readout: digits roll, everything else stays put.
final class Roller: CALayer {
    private var face = NSFont.systemFont(ofSize: 20)
    private var cells: [(char: Character, column: CALayer?)] = []
    private(set) var width: CGFloat = 0

    convenience init(_ font: NSFont) { self.init(); face = font }

    private func glyph(_ c: Character) -> Label {
        let l = Label(face); l.set(String(c), Palette.text, x: 0); return l
    }

    func set(_ s: String, animate: Bool) {
        let chars = Array(s)
        let sameShape = chars.count == cells.count && zip(chars, cells).allSatisfy { $0.isNumber == ($1.column != nil) && ($0.isNumber || $0 == $1.char) }
        if !sameShape { rebuild(chars) }
        for (i, c) in chars.enumerated() {
            guard let col = cells[i].column, let d = c.wholeNumberValue else { continue }
            let target = CGFloat(d) * 30
            if animate, sameShape, cells[i].char != c {
                let a = CASpringAnimation(keyPath: "transform.translation.y")
                a.fromValue = col.presentation()?.value(forKeyPath: "transform.translation.y") ?? col.value(forKeyPath: "transform.translation.y")
                a.toValue = target; a.mass = 1; a.stiffness = 170; a.damping = 22
                a.duration = a.settlingDuration
                col.add(a, forKey: "roll")
            }
            quietly { col.setValue(target, forKeyPath: "transform.translation.y") }
            cells[i].char = c
        }
    }

    private func rebuild(_ chars: [Character]) {
        quietly {
            sublayers?.forEach { $0.removeFromSuperlayer() }
            cells = []; var x: CGFloat = 0
            for c in chars {
                let g = glyph(c), w = g.textWidth - 1
                if c.isNumber {
                    let cell = CALayer(), col = CALayer(); cell.masksToBounds = true
                    cell.frame = CGRect(x: x, y: 0, width: w + 1, height: 30)
                    for d in 0...9 { let n = glyph(Character(String(d))); n.frame.origin.y -= CGFloat(d) * 30; col.addSublayer(n) }
                    cell.addSublayer(col); addSublayer(cell); cells.append((c, col))
                } else { g.frame.origin.x = x; addSublayer(g); cells.append((c, nil)) }
                x += w
            }
            width = x
        }
    }
}

/// A thin bar that fills up, with an optional white mark. Cut into parts only when each part is something real.
final class Meter: CALayer {
    private let fill = CALayer(), mark = CALayer(), cuts = CALayer()
    override init() { super.init(); build() }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    private func build() {
        cornerRadius = 1.5; backgroundColor = Palette.track.cgColor
        fill.cornerRadius = 1.5; fill.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]; addSublayer(fill); addSublayer(cuts)
        mark.backgroundColor = Palette.text.cgColor; mark.borderColor = .black; mark.borderWidth = 1; mark.cornerRadius = 1; addSublayer(mark)
    }
    func cut(into parts: Int) {
        for i in 1..<parts {
            let c = CALayer(); c.backgroundColor = .black; cuts.addSublayer(c)
            c.frame = CGRect(x: ((bounds.width * CGFloat(i) / CGFloat(parts) - 0.5) * 2).rounded() / 2, y: 0, width: 1, height: bounds.height)
        }
    }
    func set(_ part: Double, _ tint: NSColor, mark at: Double? = nil) {
        let w = bounds.width
        fill.frame = CGRect(x: 0, y: 0, width: max(3, w * CGFloat(min(max(part, 0), 1))), height: 3); fill.backgroundColor = tint.cgColor
        mark.isHidden = at == nil
        mark.frame = CGRect(x: ((w - 4) * CGFloat(at ?? 0)).rounded(), y: -3, width: 4, height: 9)
        for c in cuts.sublayers ?? [] { c.opacity = at != nil && abs(c.frame.midX - mark.frame.midX) < 4.5 ? 0 : 1 }      // the mark is a cut already
    }
}

/// "5h 11%" over a meter. The white mark is how much of the window's time has gone: while the
/// fill stays behind it, the limit will last. Each part is an hour of the five, or a day of the week. Green lasts, amber runs out early, red is nearly gone.
final class Gauge: CALayer {
    static let width: CGFloat = 62
    private let tag = Label(roundedFont(13, .medium)), amount = Label(roundedFont(13, .semibold)), meter = Meter()
    private var title = "", said = ""
    convenience init(_ t: String, parts: Int) {
        self.init(); title = t
        meter.frame = CGRect(x: 0, y: 3, width: Self.width, height: 3); meter.cut(into: parts)
        for l in [tag, amount, meter] as [CALayer] { addSublayer(l) }
    }
    func set(_ w: PlanLimits.Window?, old: Bool) {
        let used = w?.used ?? 0, over = w?.short != nil, tint = over ? (used >= 90 ? Palette.danger : Palette.caution) : (used >= 90 ? Palette.caution : Palette.good)
        let now = "\(w.map { Int($0.used.rounded()) } ?? -1) \(Int((w?.gone ?? 0) * 60)) \(over) \(old)"
        guard now != said else { return }
        said = now
        quietly {
            tag.set(title, Palette.dim, x: 0)
            amount.set(w.map { "\(Int($0.used.rounded()))%" } ?? "–", over || used >= 90 ? tint : Palette.text, x: 0)
            amount.frame.origin.x = Self.width - amount.textWidth + 1
        }
        // An old reading fades, unless it is a warning: usage only climbs until the reset.
        animated(Motion.meter) { meter.set(used / 100, tint, mark: w?.gone); opacity = old && !over && used < 90 ? 0.5 : 1 }
    }
}

/// The shape of every key: the corners of the Touch Bar's own, a little lower so the strip can breathe.
enum Cap { static let radius: CGFloat = 6, height: CGFloat = 26, y = (30 - height) / 2 }

/// Brightness or volume: a key filled to its level. Pressed, it lights up and the slider grows
/// out of it; pressed again, the slider goes back in.
final class LevelPill: CALayer {
    static let full = Palette.p3(1, 1, 1, 0.42)
    private let fill = CALayer(), symbol = CALayer()
    private var said = "", level = -1.0
    var lit = false { didSet { backgroundColor = (lit ? Palette.text : Palette.key).cgColor; fill.opacity = lit ? 0 : 1 } }
    convenience init(at box: CGRect) {
        self.init(); frame = box; cornerRadius = Cap.radius; masksToBounds = true; backgroundColor = Palette.key.cgColor
        fill.backgroundColor = Self.full.cgColor
        for l in [fill, symbol] { addSublayer(l) }
    }
    /// nil when there is nothing to set, such as the volume of some displays.
    /// `waves` lights part of the symbol, which keeps its width, so it never shifts.
    func set(_ v: Double?, _ name: String, waves: Double? = nil, off: Bool = false) {
        let now = "\(name) \(waves ?? 1) \(v == nil) \(lit)", part = off ? 0 : v ?? 0
        if now != said {
            let first = said.isEmpty; said = now
            let c = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium).applying(.init(paletteColors: [lit ? .black : v == nil ? Palette.faint : Palette.text]))
            if let i = (waves.map { NSImage(systemSymbolName: name, variableValue: $0, accessibilityDescription: nil) } ?? NSImage(systemSymbolName: name, accessibilityDescription: nil))?.withSymbolConfiguration(c) {
                quietly {
                    symbol.contentsScale = 2; symbol.contents = i.layerContents(forContentsScale: 2)
                    symbol.bounds = CGRect(origin: .zero, size: i.size); symbol.position = CGPoint(x: bounds.midX, y: bounds.midY)
                }
                if !first, !Motion.calm {
                    let a = CABasicAnimation(keyPath: "transform.scale"); a.fromValue = 0.9; a.toValue = 1; a.duration = Motion.swap; a.timingFunction = Motion.curve
                    symbol.add(a, forKey: "swap")
                }
            }
        }
        guard abs(part - level) > 0.004 else { return }
        level = part; animated(Motion.resize) { fill.frame = CGRect(x: 0, y: 0, width: bounds.width * part, height: bounds.height) }
    }
}
