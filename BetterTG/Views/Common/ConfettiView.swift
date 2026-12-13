// ConfettiView.swift

import SwiftUI

// MARK: - ConfettiView

/// Telegram's success confetti (ConfettiEffect): pieces fall from the top and burst in from both
/// lower sides, then the view calls `onFinish` once they've all dropped off the bottom.
struct ConfettiView: View {
    // MARK: Internal

    let onFinish: () -> Void

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let simulation = simulation
                simulation.step(to: timeline.date, size: size)
                for particle in simulation.particles {
                    var layer = context
                    layer.translateBy(x: particle.x, y: particle.y)
                    layer.rotate(by: .radians(Double(particle.rotation)))
                    layer.fill(particle.path, with: .color(particle.color))
                }
                if simulation.isFinished, !simulation.didReportFinish {
                    simulation.didReportFinish = true
                    Task { @MainActor in onFinish() }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Private

    @State private var simulation = ConfettiSimulation()
}

// MARK: - ConfettiSimulation

/// The particle physics, ported from Telegram's ConfettiView.
private final class ConfettiSimulation {
    // MARK: Internal

    struct Particle {
        var x: CGFloat
        var y: CGFloat
        var velocityX: Float
        var velocityY: Float
        let mass: Float
        let angularVelocity: Float
        var rotation: Float = 0
        let type: Int
        let path: Path
        let color: Color
    }

    private(set) var particles = [Particle]()
    private(set) var isFinished = false
    var didReportFinish = false

    func step(to date: Date, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        guard let previousDate else {
            makeParticles(size: size)
            previousDate = date
            return
        }
        let dt = Float(date.timeIntervalSince(previousDate))
        self.previousDate = date
        guard dt > 0, !isFinished else { return }
        advance(dt: min(dt, 0.1), height: size.height)
    }

    // MARK: Private

    private static let colors: [Color] = [
        Color(red: 0x56 / 255, green: 0xCE / 255, blue: 0x6B / 255),
        Color(red: 0xCD / 255, green: 0x89 / 255, blue: 0xD0 / 255),
        Color(red: 0x1E / 255, green: 0x9A / 255, blue: 0xFF / 255),
        Color(red: 0xFF / 255, green: 0x87 / 255, blue: 0x24 / 255),
    ]

    private static let typeDelays: [Float] = [0.0, 0.01, 0.08]

    private var previousDate: Date?
    private var localTime: Float = 0
    private var slowdownStarts: [Float?] = [nil, nil, nil]

    /// Telegram's two piece shapes, a dot and a short streak, each in the four colours.
    private static func shapes() -> [(Path, Color)] {
        var shapes = [(Path, Color)]()
        for kind in 0..<2 {
            for color in colors {
                let size = kind == 0 ? CGSize(width: 8, height: 8) : CGSize(width: 2, height: 6)
                let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
                let path = kind == 0 ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: size.width / 2)
                shapes.append((path, color))
            }
        }
        return shapes
    }

    private static func scaled(_ path: Path) -> Path {
        let scale = CGFloat(Float.random(in: 0.8..<1.6))
        return path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    private func makeParticles(size: CGSize) {
        let shapes = Self.shapes()
        for index in 0..<70 {
            let (path, color) = shapes[index % shapes.count]
            particles.append(Particle(
                x: CGFloat.random(in: 0..<size.width),
                y: CGFloat.random(in: -size.height..<0),
                velocityX: 0,
                velocityY: Float.random(in: 3..<5),
                mass: Float.random(in: 40..<50),
                angularVelocity: Float.random(in: 1..<6),
                type: 0,
                path: Self.scaled(path),
                color: color,
            ))
        }

        let originYBase = Float(size.height * 9 / 10)
        let velocityScaling = 2400 * Float(size.height) / 896
        let velocityBase = Float.pi / 2 + atanf(originYBase / Float(size.width * 0.8))
        let amplitudeDiameter: CGFloat = 230
        for side in 0..<2 {
            let sign: Float = side == 0 ? 1 : -1
            let baseX = side == 0 ? -amplitudeDiameter / 2 : size.width + amplitudeDiameter / 2
            for index in 0..<40 {
                let angle = Float.random(in: 0..<Float.pi * 2)
                let amplitude = Float.random(in: 0..<Float(amplitudeDiameter / 2))
                let velocity = Float.random(in: 1.1..<1.3) * velocityScaling
                let velocityAngle = Float.random(in: velocityBase - 0.09..<velocityBase + 0.09)
                let (path, color) = shapes[index % shapes.count]
                particles.append(Particle(
                    x: baseX + CGFloat(cosf(angle) * amplitude),
                    y: CGFloat(originYBase + sinf(angle) * amplitude),
                    velocityX: sign * velocity * sinf(velocityAngle),
                    velocityY: velocity * cosf(velocityAngle),
                    mass: Float.random(in: 110..<120),
                    angularVelocity: Float.random(in: 1..<6),
                    type: index % 3,
                    path: Self.scaled(path),
                    color: color,
                ))
            }
        }
    }

    private func advance(dt: Float, height: CGFloat) {
        slowdownStarts[0] = 0.33
        var typeDts = [Float]()
        for type in 0..<3 {
            let time = localTime - Self.typeDelays[type]
            if time < 0 {
                typeDts.append(0)
            } else if let start = slowdownStarts[type], time >= start, time <= start + 0.7 {
                let elapsed = time - start
                let raw: Float =
                    if elapsed < 0.05 {
                        elapsed / 0.05
                    } else if elapsed >= 0.5 {
                        1 - (elapsed - 0.5) / 0.2
                    } else {
                        1
                    }
                let transition = raw * raw
                typeDts.append(dt * (0.8 * transition + (1 - transition)))
            } else {
                typeDts.append(dt)
            }
        }
        localTime += dt

        let turbulence = (0..<20).map { _ in Float.random(in: -16..<16) * 60 }
        var positiveVelocity = [false, false, false]
        var aboveGround = false
        let ground = height + 30
        for index in particles.indices {
            let localDt = typeDts[particles[index].type]
            guard localDt != 0 else { continue }
            var particle = particles[index]
            particle.x += CGFloat(particle.velocityX * localDt)
            particle.y += CGFloat(particle.velocityY * localDt)
            particle.rotation += particle.angularVelocity * localDt
            particle.velocityY += 9.8 * particle.mass * localDt
            if particle.velocityY < 0 {
                particle.velocityX *= 0.93
                particle.velocityY *= 0.93
            } else {
                particle.velocityX += turbulence[index % turbulence.count] * localDt
                positiveVelocity[particle.type] = true
            }
            particles[index] = particle
            if particle.y < ground {
                aboveGround = true
            }
        }
        for type in 0..<3 where positiveVelocity[type] && slowdownStarts[type] == nil {
            slowdownStarts[type] = max(0, localTime - Self.typeDelays[type])
        }
        if !aboveGround {
            isFinished = true
        }
    }
}
