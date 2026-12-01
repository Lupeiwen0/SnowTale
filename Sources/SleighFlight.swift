import Cocoa
import ImageIO
import SpriteKit

private struct SleighFlightArt {
    static let santaSleigh = image("SantaSleigh", maxPixels: 640).map { SKTexture(cgImage: $0) }
    static let giftSleigh = image("GiftSleigh", maxPixels: 640).map { SKTexture(cgImage: $0) }

    static let shared: SleighFlightArt? = {
        guard let sheet = image("ReindeerRig", maxPixels: 544) else { return nil }

        // Sprite regions in the 1254 × 1254 source sheet, measured from its upper left.
        let scale = CGFloat(sheet.width) / 1254
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let bodyRect = CGRect(x: 168, y: 0, width: 968, height: 716).applying(transform).integral
        let frontRect = CGRect(x: 291, y: 780, width: 121, height: 470).applying(transform).integral
        let rearRect = CGRect(x: 782, y: 775, width: 184, height: 467).applying(transform).integral
        guard let body = sheet.cropping(to: bodyRect),
              let frontLeg = sheet.cropping(to: frontRect),
              let rearLeg = sheet.cropping(to: rearRect) else { return nil }
        return SleighFlightArt(body: SKTexture(cgImage: body),
                               frontLeg: SKTexture(cgImage: frontLeg),
                               rearLeg: SKTexture(cgImage: rearLeg),
                               glint: glintTexture())
    }()

    let body: SKTexture
    let frontLeg: SKTexture
    let rearLeg: SKTexture
    let glint: SKTexture?

    private static func image(_ name: String, maxPixels: Int) -> CGImage? {
        let url = SnowTaleResources.directory.appendingPathComponent("FlightArt/\(name).png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
                                                       [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    private static func glintTexture() -> SKTexture? {
        let width = 24
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: width,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: colorSpace, colors: [
                CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                CGColor(red: 1, green: 1, blue: 1, alpha: 0.36),
                CGColor(red: 1, green: 1, blue: 1, alpha: 0),
              ] as CFArray, locations: [0, 0.38, 1]) else { return nil }
        let center = CGPoint(x: 12, y: 12)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 12, options: [])
        return context.makeImage().map { SKTexture(cgImage: $0) }
    }
}

private struct FlyingReindeer {
    let node = SKNode()
    private let body: SKNode
    private let harnessRing = CGPoint(x: 13, y: 4)
    private let basePosition: CGPoint
    private let phase: CGFloat
    private let legs: [SKSpriteNode]

    init(art: SleighFlightArt, position: CGPoint, distant: Bool, leading: Bool, phase: CGFloat) {
        let body = SKNode()
        self.body = body
        basePosition = position
        self.phase = phase
        node.position = position
        node.setScale(distant ? 0.87 : 1)
        node.zPosition = distant ? 3 : 6
        node.name = "flying-reindeer"
        node.addChild(body)
        let coatTint = NSColor(srgbRed: 0.27, green: 0.33, blue: 0.46, alpha: 1)

        let coat = SKSpriteNode(texture: art.body, size: CGSize(width: 98, height: 72.5))
        coat.anchorPoint = CGPoint(x: 0.50, y: 0.20)
        coat.zPosition = 2
        coat.color = coatTint
        coat.colorBlendFactor = distant ? 0.18 : 0
        body.addChild(coat)

        // The near and far pair share painted leg textures, with individual strides and depth.
        legs = (0..<4).map { index in
            let front = index >= 2
            let farSide = index.isMultiple(of: 2)
            let leg = SKSpriteNode(texture: front ? art.frontLeg : art.rearLeg,
                                   size: CGSize(width: front ? 10.8 : 17.5, height: front ? 42 : 45))
            leg.anchorPoint = CGPoint(x: front ? 0.58 : 0.65, y: 0.93)
            leg.position = CGPoint(x: (front ? 18 : -30) + (farSide ? -5 : 1), y: farSide ? 2 : -2)
            leg.zPosition = farSide ? 0 : 1
            leg.color = coatTint
            leg.colorBlendFactor = (distant ? 0.17 : 0.02) + (farSide ? 0.22 : 0)
            body.addChild(leg)
            return leg
        }

        if leading {
            let nose = SKShapeNode(circleOfRadius: 2.6)
            nose.name = "lead-nose"
            nose.position = CGPoint(x: 45.6, y: 34.6)
            nose.fillColor = NSColor(srgbRed: 0.96, green: 0.29, blue: 0.31, alpha: 1)
            nose.strokeColor = .clear
            nose.glowWidth = 2
            nose.zPosition = 3
            body.addChild(nose)
        }
    }

    func update(elapsed: CGFloat, reducedMotion: Bool) {
        let stride = phase + (reducedMotion ? 0 : elapsed * .pi * 3.15)
        if !reducedMotion {
            node.position.y = basePosition.y + 3.9 * sin(stride - 0.6)
            body.zRotation = 0.049 * sin(stride - 0.35)
        }

        for (index, leg) in legs.enumerated() {
            let front = index >= 2
            let offset: CGFloat = front ? -0.6 : 2.05
            let sideDelay: CGFloat = index.isMultiple(of: 2) ? 0.84 : 0
            let gait = stride + offset - sideDelay
            leg.zRotation = (front ? 0.25 : -0.30) + sin(gait) * (front ? 0.71 : 0.76)
            leg.yScale = 1 - 0.18 * max(0, cos(gait - 0.5))
        }
    }

    func harnessPoint(in formation: SKNode) -> CGPoint {
        body.convert(harnessRing, to: formation)
    }
}

final class SleighFlightNode: SKNode {
    enum Stage {
        case desktop
        case screensaver

        var scale: CGFloat { self == .desktop ? 1 : 0.57 }
        var rise: CGFloat { self == .desktop ? 29 : 37 }
        var trailRate: CGFloat { self == .desktop ? 18 : 11 }
    }

    let direction: CGFloat
    private let stage: Stage
    private let viewport: CGSize
    private let baseline: CGFloat
    private let margin: CGFloat
    private let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private let formation = SKNode()
    private let sleigh: SKSpriteNode
    private let reinShadow = SKShapeNode()
    private let reins = SKShapeNode()
    private let deer: [FlyingReindeer]
    private let handPosition: CGPoint
    private let glint: SKTexture?
    private let trail = SKNode()
    private var lastGlintTime: CGFloat = 0

    static func make(withSanta: Bool, stage: Stage, viewport: CGSize, altitude: CGFloat,
                     direction: CGFloat, topInset: CGFloat = 12) -> SleighFlightNode? {
        guard let art = SleighFlightArt.shared,
              let sleighTexture = withSanta ? SleighFlightArt.santaSleigh : SleighFlightArt.giftSleigh else { return nil }
        return SleighFlightNode(art: art, sleighTexture: sleighTexture, withSanta: withSanta, stage: stage,
                                viewport: viewport, altitude: altitude, direction: direction, topInset: topInset)
    }

    private init(art: SleighFlightArt, sleighTexture: SKTexture, withSanta: Bool, stage: Stage,
                 viewport: CGSize, altitude: CGFloat, direction: CGFloat, topInset: CGFloat) {
        self.stage = stage
        self.viewport = viewport
        self.direction = direction
        let sleighX: CGFloat = withSanta ? -320 : -155
        let leadX: CGFloat = 280
        let trailingReach = -sleighX + 95
        let leadingReach = (withSanta ? leadX : 19) + 60
        let screenFit = max(0.45, min(1.18, viewport.width / 1260, viewport.height / 770))
        let widthFit = viewport.width * 0.70 / (trailingReach + leadingReach)
        let scale = min(screenFit * stage.scale, widthFit)
        margin = max(trailingReach, leadingReach) * scale + 24
        baseline = min(altitude, viewport.height - 110 * scale - stage.rise - topInset)
        handPosition = CGPoint(x: 52, y: withSanta ? 12 : 6)
        sleigh = SKSpriteNode(texture: sleighTexture,
                              size: CGSize(width: 170, height: 113.33))

        let pairCenters: [CGFloat] = withSanta ? [-169, -57, 55, 167] : [-5.5]
        var team: [FlyingReindeer] = []
        for (pair, center) in pairCenters.enumerated() {
            let rise = CGFloat(pair) * 5
            let phase = CGFloat(pair) * 1.14
            let stagger: CGFloat = withSanta ? 17 : 24.5
            team.append(FlyingReindeer(art: art, position: CGPoint(x: center - stagger, y: 24 + rise),
                                       distant: true, leading: false, phase: phase + 1.95))
            team.append(FlyingReindeer(art: art, position: CGPoint(x: center + stagger, y: -13 + rise),
                                       distant: false, leading: !withSanta, phase: phase + 0.18))
        }
        if withSanta {
            // Eight reindeer pull in pairs, with Rudolph alone at the head of the team.
            team.append(FlyingReindeer(art: art, position: CGPoint(x: leadX, y: 23),
                                       distant: false, leading: true, phase: 1.41))
        }
        deer = team
        glint = art.glint
        super.init()
        name = "sleigh-flight"
        setScale(scale)
        xScale = direction * scale
        if stage == .screensaver { alpha = 0.86 }
        addChild(formation)

        sleigh.name = withSanta ? "santa-sleigh" : "gift-sleigh"
        sleigh.position = CGPoint(x: sleighX, y: -11)
        sleigh.zPosition = 7
        formation.addChild(sleigh)
        for reindeer in deer { formation.addChild(reindeer.node) }

        reinShadow.lineCap = .round
        reinShadow.lineWidth = 2.7
        reinShadow.strokeColor = NSColor(srgbRed: 0.30, green: 0.15, blue: 0.09, alpha: 0.78)
        reins.lineCap = .round
        reins.lineWidth = 1.3
        reins.strokeColor = NSColor(srgbRed: 0.98, green: 0.77, blue: 0.43, alpha: 0.91)
        reinShadow.zPosition = 1
        reins.zPosition = 2
        formation.addChild(reinShadow)
        formation.addChild(reins)

        setPresentation(elapsed: 0, duration: 1)
    }

    required init?(coder: NSCoder) { fatalError("SleighFlightNode is constructed from bundled artwork") }

    func fly(in parent: SKNode, duration: TimeInterval, completion: @escaping () -> Void) {
        if glint != nil, !reducedMotion {
            trail.zPosition = zPosition - 1
            parent.addChild(trail)
        }
        parent.addChild(self)
        let motion = SKAction.customAction(withDuration: duration) { [weak self] _, elapsed in
            guard let self else { return }
            self.setPresentation(elapsed: elapsed, duration: duration)
            self.leaveStardust(at: elapsed)
        }
        run(.sequence([motion, .run { [weak self] in
            self?.removeFromParent()
            completion()
        }]))
    }

    override func removeFromParent() {
        trail.removeFromParent()
        super.removeFromParent()
    }

    func giftReleasePoint(in parent: SKNode) -> CGPoint {
        sleigh.convert(CGPoint(x: -54, y: 24), to: parent)
    }

    func setPresentation(elapsed: CGFloat, duration: TimeInterval) {
        let progress = min(max(0, elapsed / max(0.1, duration)), 1)
        // Enter and exit briskly, with a steadier pass through the visible part of the screen.
        let glide = progress + 0.038 * sin(2 * .pi * progress)
        let distance = viewport.width + margin * 2
        let x = -margin + distance * glide
        let rise = reducedMotion ? 0 : stage.rise
        let wave: CGFloat = reducedMotion ? 0 : 3.5 * sin(progress * .pi * 4)
        position = CGPoint(x: direction > 0 ? x : viewport.width - x,
                           y: baseline + rise * sin(progress * .pi) + wave)
        zRotation = direction * (rise * .pi / max(1, distance)) * cos(progress * .pi)
        if !reducedMotion {
            sleigh.position.y = -11 + 2.3 * sin(elapsed * 4.4 - 0.6)
            sleigh.zRotation = 0.026 * sin(elapsed * 4.4 - 1.1)
        }
        for reindeer in deer { reindeer.update(elapsed: elapsed, reducedMotion: reducedMotion) }
        updateReins()
    }

    private func updateReins() {
        let hand = sleigh.convert(handPosition, to: formation)
        let path = CGMutablePath()
        let pairedCount = deer.count - deer.count % 2
        let leader = pairedCount < deer.count ? deer[pairedCount].harnessPoint(in: formation) : nil
        // The near and far lanes pass through each pair, then converge at the leader.
        for lane in 0..<2 {
            var previous = CGPoint(x: hand.x, y: hand.y + (lane == 0 ? 1.2 : -0.6))
            path.move(to: previous)
            for index in stride(from: lane, to: pairedCount, by: 2) {
                let end = deer[index].harnessPoint(in: formation)
                let slack: CGFloat = index < 2 ? 8 : 5.5
                path.addQuadCurve(to: end, control: CGPoint(x: (previous.x + end.x) / 2,
                                                           y: (previous.y + end.y) / 2 - slack))
                previous = end
            }
            if let leader {
                path.addQuadCurve(to: leader, control: CGPoint(x: (previous.x + leader.x) / 2,
                                                               y: (previous.y + leader.y) / 2 - 5.5))
            }
        }
        reinShadow.path = path
        reins.path = path
    }

    private func leaveStardust(at elapsed: CGFloat) {
        guard let glint, trail.parent != nil, elapsed - lastGlintTime >= 1 / stage.trailRate else { return }
        lastGlintTime = elapsed
        let spark = SKSpriteNode(texture: glint)
        let diameter = CGFloat.random(in: 5...12) * yScale
        spark.size = CGSize(width: diameter, height: diameter)
        spark.color = Bool.random() ? NSColor(srgbRed: 1, green: 0.78, blue: 0.47, alpha: 1) : .white
        spark.colorBlendFactor = 1
        spark.alpha = CGFloat.random(in: 0.56...0.86)
        spark.position = sleigh.convert(CGPoint(x: CGFloat.random(in: -77 ... -61),
                                               y: CGFloat.random(in: -49 ... -37)), to: trail)
        trail.addChild(spark)
        let lifetime = Double.random(in: 0.65...1.04)
        spark.run(.sequence([
            .group([.moveBy(x: -direction * CGFloat.random(in: 12...34), y: CGFloat.random(in: -16...4),
                            duration: lifetime), .fadeOut(withDuration: lifetime), .scale(to: 0.24, duration: lifetime)]),
            .removeFromParent(),
        ]))
    }
}
