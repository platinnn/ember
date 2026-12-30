import AppKit

// Spoilers! These are Ember's Easter eggs. Go and find them on the strip first.
//
// The rule for all of them: a surprise never costs you anything. It takes no space, changes no
// level or setting, never covers someone waiting for you, and is over in seconds.

/// 1. He dresses for the day.
enum Hat: Equatable {
    case witch, santa, party

    static func on(_ day: Date, _ calendar: Calendar = Calendar(identifier: .gregorian)) -> Hat? {
        let d = calendar.dateComponents([.month, .day], from: day)
        switch (d.month!, d.day!) {
        case (10, 31): return .witch
        case (12, 24...26): return .santa
        case (12, 31), (1, 1): return .party
        default: return nil
        }
    }

    /// Pixels on the mascot's own grid, from the top of his head up: x, y, width, height, colour.
    var pixels: [(CGFloat, CGFloat, CGFloat, CGFloat, NSColor)] {
        let white = Palette.p3(1, 1, 1)
        switch self {
        case .witch:
            let cloth = Palette.p3(0.52, 0.34, 0.86)
            return [(3, 9.5, 10, 1, cloth), (5.5, 10.5, 5, 1, Palette.p3(1, 0.62, 0.2)), (6.5, 11.5, 3.5, 1, cloth), (8.5, 12.5, 2, 0.5, cloth)]
        case .santa:
            let red = Palette.p3(0.93, 0.16, 0.16)
            return [(3, 9.5, 10, 1.25, white), (4, 10.75, 8, 1, red), (6, 11.75, 6.5, 1, red), (12, 10.75, 2, 2, white)]
        case .party:
            let gold = Palette.p3(1, 0.8, 0.25), pink = Palette.p3(1, 0.36, 0.62)
            return [(5, 9.5, 6, 1, gold), (5.75, 10.5, 4.5, 1, pink), (6.5, 11.5, 3, 0.75, gold), (7.25, 12.25, 1.5, 0.75, white)]
        }
    }
}

enum Eggs {
    /// 2. Midnight on New Year's Eve gets fireworks. After a sleep it is too late for them.
    static func isNewYear(_ now: Date, _ calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        let d = calendar.dateComponents([.month, .day, .hour, .minute], from: now)
        return d.month == 1 && d.day == 1 && d.hour == 0 && d.minute! < 2
    }
    static func fireworks(in layer: CALayer, width: CGFloat) {
        let colors = [Palette.p3(1, 0.8, 0.25), Palette.p3(1, 0.36, 0.62), Palette.p3(0.45, 0.85, 1), Palette.p3(1, 1, 1), Palette.p3(1, 0.5, 0.2)]
        for i in 0..<30 {
            let at = CGPoint(x: .random(in: 110...(width - 160)), y: .random(in: 12...22)), color = colors[i % colors.count]
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.22 + .random(in: 0...0.1)) { burst(in: layer, at: at, color, big: true) }
        }
    }

    /// 3. Five quick taps and he does a somersault.
    private static var taps: [Double] = []
    static func tickled(at now: Double = CACurrentMediaTime()) -> Bool {
        taps = taps.filter { now - $0 < 1.8 } + [now]
        guard taps.count >= 5 else { return false }
        taps = []; return true
    }

    /// 4. Catch him while he is out walking. He keeps count.
    static var caught: Int {
        get { UserDefaults.standard.integer(forKey: "caught") }
        set { UserDefaults.standard.set(newValue, forKey: "caught") }
    }

    // 5. Volume goes to 11, and 6. full brightness needs sunglasses: see `past(_:)` in StripView.

    static func burst(in layer: CALayer, at: CGPoint, _ color: NSColor, big: Bool = false) {
        let n = big ? 40 : 26, bits = (0..<n).map { i -> CALayer in
            let s = CALayer(), a = Double(i) / Double(n) * 2 * .pi + .random(in: -0.1...0.1), r = CGFloat.random(in: 18...(big ? 72 : 46)), size: CGFloat = big && i % 2 == 0 ? 3 : 2
            s.bounds = CGRect(x: 0, y: 0, width: size, height: size); s.position = at; s.opacity = 0; s.backgroundColor = color.cgColor; layer.addSublayer(s)
            let fly = CABasicAnimation(keyPath: "position"); fly.fromValue = at
            fly.toValue = CGPoint(x: at.x + cos(a) * r, y: at.y + sin(a) * r * 0.5 - 4)          // flatter than it is wide, like the strip
            let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0.4, 0.9, 0]; fade.keyTimes = [0, 0.4, 0.55, 0.65, 1]
            let all = CAAnimationGroup(); all.animations = [fly, fade]; all.duration = .random(in: 0.7...(big ? 1.4 : 1.1))
            all.timingFunction = CAMediaTimingFunction(controlPoints: 0.1, 0.8, 0.3, 1); s.add(all, forKey: "burst"); return s
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { bits.forEach { $0.removeFromSuperlayer() } }
    }
}
