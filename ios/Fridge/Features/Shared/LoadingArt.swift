import SwiftUI

/// Pictures for the waits: the scan (the user's photo being scanned) and recipe ideas (food
/// orbiting the current step). Still when Reduce Motion is on.

/// The photo inside green scan brackets (like the app icon), with a light sweeping down it.
struct ScanningPhotoView: View {
    let images: [UIImage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(images.prefix(2).enumerated()), id: \.offset) { _, image in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: images.count > 1 ? 130 : 220, height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay { if !reduceMotion { ScanSweep().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) } }
            }
        }
        .padding(18)
        .overlay(ScanBrackets().stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round)))
        .accessibilityHidden(true)
    }
}

/// A soft green band moving top to bottom, again and again.
private struct ScanSweep: View {
    var body: some View {
        TimelineView(.animation) { context in
            GeometryReader { geo in
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2
                let y = geo.size.height * (t * 1.3 - 0.15)
                LinearGradient(colors: [.green.opacity(0), .green.opacity(0.45), .green.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 70)
                    .offset(y: y - 35)
                    .blendMode(.plusLighter)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Four corner brackets around a rectangle.
private struct ScanBrackets: Shape {
    func path(in r: CGRect) -> Path {
        let l = min(r.width, r.height) * 0.16
        var p = Path()
        for (corner, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                                 (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: corner.x, y: corner.y + dy * l))
            p.addLine(to: corner)
            p.addLine(to: CGPoint(x: corner.x + dx * l, y: corner.y))
        }
        return p
    }
}

/// A circle with food icons slowly orbiting the current step's icon.
struct OrbitingFoodView: View {
    let center: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let foods = ["carrot.fill", "fish.fill", "leaf.fill", "cup.and.saucer.fill", "flame.fill", "drop.fill"]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 24) / 24
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.10))
                Circle().stroke(Color.accentColor.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
                    .padding(26)
                ForEach(Array(Self.foods.enumerated()), id: \.offset) { i, name in
                    let angle = (Double(i) / Double(Self.foods.count) + turn) * 2 * .pi
                    Image(systemName: name)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.accentColor.opacity(0.75))
                        .offset(x: cos(angle) * 74, y: sin(angle) * 74)
                }
                Image(systemName: center)
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 92, height: 92)
                    .background(Circle().fill(Color.accentColor))
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.default, value: center)
            }
            .frame(width: 200, height: 200)
        }
        .accessibilityHidden(true)
    }
}
