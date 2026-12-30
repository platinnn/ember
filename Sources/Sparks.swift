import AppKit

/// What the strip does when a session finishes: glowing pixels, the size of the mascot's own, thrown
/// along the strip. They start white-hot, cool as they fly, and are gone in about two seconds.
enum Sparks {
    static func fly(in layer: CALayer, from: CGPoint, width: CGFloat) {
        for _ in 0..<110 {
            let s = CALayer(), size = CGFloat([2, 3, 3, 4].randomElement()!), far = pow(CGFloat.random(in: 0...1), 1.3)
            let end = from.x + 40 + far * (width - from.x - 40), time = 1 + Double(far) * 0.6 + .random(in: 0...0.3), wait = Double.random(in: 0...0.12)
            s.bounds = CGRect(x: 0, y: 0, width: size, height: size); s.position = from; s.opacity = 0; layer.addSublayer(s)

            let path = CGMutablePath(); path.move(to: from)
            path.addQuadCurve(to: CGPoint(x: end, y: .random(in: -4...16)), control: CGPoint(x: from.x + (end - from.x) * 0.6, y: .random(in: 14...44)))
            let fly = CAKeyframeAnimation(keyPath: "position"); fly.path = path; fly.calculationMode = .paced
            fly.timingFunction = CAMediaTimingFunction(controlPoints: 0.15, 0.6, 0.45, 1)
            let cool = CAKeyframeAnimation(keyPath: "backgroundColor"); cool.values = [Palette.p3(1, 0.95, 0.85).cgColor] + [1, 0.75, 0.55, 0.3].map { Palette.heat($0) }
            let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0.5, 1, 0.8, 0]; fade.keyTimes = [0, 0.5, 0.58, 0.66, 0.8, 1]
            for a in [fly, cool, fade] { a.duration = time }
            let all = CAAnimationGroup(); all.animations = [fly, cool, fade]; all.duration = time
            all.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + wait; s.add(all, forKey: "spark")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [old = layer.sublayers ?? []] in old.forEach { $0.removeFromSuperlayer() } }
    }
}
