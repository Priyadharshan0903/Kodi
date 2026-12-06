import SwiftUI

// Original hand-drawn wooden peg, retained as an appearance option.
struct Clip: View {
    var body: some View {
        Canvas { g, _ in
            func poly(_ pts: [(CGFloat, CGFloat)]) -> Path {
                var p = Path()
                p.addLines(pts.map { CGPoint(x: $0.0, y: $0.1) })
                p.closeSubpath()
                return p
            }
            let left: [(CGFloat, CGFloat)] = [
                (3, 1), (5, 0), (9, 1), (10.6, 20), (10.6, 52), (7, 54), (5, 52), (3.5, 38), (6, 34), (3, 31),
                (3, 22), (1.5, 12),
            ]
            for (n, pts) in [left, left.map { (22 - $0.0, $0.1) }].enumerated() {
                let leg = poly(pts)
                g.fill(
                    leg,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.96, green: 0.80, blue: 0.55),
                            Color(red: 0.70, green: 0.48, blue: 0.26),
                        ]),
                        startPoint: CGPoint(x: n == 0 ? 1 : 11, y: 0),
                        endPoint: CGPoint(x: n == 0 ? 11 : 21, y: 0)))
                var grain = Path()
                let x: CGFloat = n == 0 ? 6 : 15
                grain.move(to: CGPoint(x: x, y: 4))
                grain.addCurve(
                    to: CGPoint(x: x + 1.5, y: 50), control1: CGPoint(x: x - 1.5, y: 18),
                    control2: CGPoint(x: x + 3, y: 34))
                g.stroke(grain, with: .color(.brown.opacity(0.45)), lineWidth: 0.7)
                g.stroke(leg, with: .color(Color(red: 0.42, green: 0.27, blue: 0.13)), lineWidth: 0.8)
            }
            var arms = Path()
            arms.addLines([
                CGPoint(x: 4.5, y: 34), CGPoint(x: 8, y: 22), CGPoint(x: 14, y: 22), CGPoint(x: 17.5, y: 34),
            ])
            let coil = Path(ellipseIn: CGRect(x: 7, y: 18, width: 8, height: 8))
            for p in [arms, coil] {
                g.stroke(p, with: .color(Color(white: 0.30)), lineWidth: 2.6)
                g.stroke(p, with: .color(Color(white: 0.86)), lineWidth: 1.3)
            }
        }
        .frame(width: 22, height: 55)
        .shadow(color: .black.opacity(0.35), radius: 2, x: 1, y: 2)
        .offset(y: -6)
    }
}
