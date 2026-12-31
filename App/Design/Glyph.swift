import SwiftUI

/// Значок интерфейса. Почти все из SF Symbols, а ползунки и корзинку с макета рисуем сами: таких символов в системе нет.
struct Glyph: View {
    static let sliders = "portic.sliders"
    static let basket = "portic.basket"

    let name: String
    let size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        switch name {
        case Self.sliders:
            SlidersShape().stroke(style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round))
                .frame(width: size * 1.15, height: size)
        case Self.basket:
            BasketShape().stroke(style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round, lineJoin: .round))
                .frame(width: size * 1.15, height: size)
        default:
            Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}

private struct SlidersShape: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        let knob = r.height * 0.15
        for (y, x) in [(r.height * 0.26, r.width * 0.64), (r.height * 0.74, r.width * 0.36)] {
            path.move(to: CGPoint(x: r.width * 0.06, y: y)); path.addLine(to: CGPoint(x: x - knob, y: y))
            path.move(to: CGPoint(x: x + knob, y: y)); path.addArc(center: CGPoint(x: x, y: y), radius: knob, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            path.move(to: CGPoint(x: x + knob, y: y)); path.addLine(to: CGPoint(x: r.width * 0.94, y: y))
        }
        return path
    }
}

private struct BasketShape: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        let top = r.height * 0.36, bottom = r.height * 0.94, corner = r.height * 0.14
        path.move(to: CGPoint(x: r.width * 0.06, y: top))
        path.addLine(to: CGPoint(x: r.width * 0.94, y: top))
        path.addArc(tangent1End: CGPoint(x: r.width * 0.84, y: bottom), tangent2End: CGPoint(x: r.width * 0.5, y: bottom), radius: corner)
        path.addArc(tangent1End: CGPoint(x: r.width * 0.16, y: bottom), tangent2End: CGPoint(x: r.width * 0.06, y: top), radius: corner)
        path.closeSubpath()
        path.move(to: CGPoint(x: r.width * 0.3, y: top))
        path.addCurve(to: CGPoint(x: r.width * 0.7, y: top), control1: CGPoint(x: r.width * 0.3, y: -r.height * 0.06),
                      control2: CGPoint(x: r.width * 0.7, y: -r.height * 0.06))
        return path
    }
}
