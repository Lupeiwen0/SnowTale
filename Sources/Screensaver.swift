import Cocoa
import QuartzCore
import SpriteKit

// MARK: - Transparent full-screen window + menu bar icon

/// Lets the very first click reach the scene even though this app is never the active app
final class OverlaySKView: SKView {
    private var frameActivity: FrameRateMode.Activity = .ambient

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyRenderBudget()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyRenderBudget()
    }

    override func layout() {
        super.layout()
        applyRenderBudget()
    }

    func setFrameActivity(_ activity: FrameRateMode.Activity) {
        guard frameActivity != activity else { return }
        frameActivity = activity
        applyFrameRate()
    }

    func applyAnimationPreferences() {
        applyFrameRate()
        applyRenderBudget()
    }

    private func applyFrameRate() {
        let fps = Cfg.frameRateMode.preferredFPS(for: frameActivity, systemLowPower: Cfg.systemLowPower)
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
    }

    func applyRenderBudget() {
        guard !isPaused, let window, let surface = layer as? CAMetalLayer, !bounds.isEmpty else { return }
        let scale = min(window.backingScaleFactor, Cfg.saveBattery ? 1 : 1.25)
        let pixels = CGSize(width: ceil(bounds.width * scale), height: ceil(bounds.height * scale))
        // Keep the scene and hit testing in points. Only limit the number and size of GPU buffers.
        if surface.maximumDrawableCount != 2 { surface.maximumDrawableCount = 2 }
        if surface.contentsScale != scale { surface.contentsScale = scale }
        if surface.drawableSize != pixels { surface.drawableSize = pixels }
    }
}

final class OverlayWindow: NSPanel {
    // Stop macOS from pushing the window below the menu bar
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 菜单栏面板可接收键盘输入，同时保持前台应用的激活状态。
final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - 🎄 温馨圣诞木屋实景屏保（真实电影级壁炉圣诞树摄影 + 暖金彩灯虚化呼吸 + 炉火微光 + 景深飘雪 + 现代锁屏倒计时）

final class AuroraScreensaverScene: SKScene {
    private var t: CGFloat = 0
    private var lastT: TimeInterval = 0
    private var flakes: [(node: SKNode, vy: CGFloat, drift: CGFloat, phase: CGFloat, rotSpd: CGFloat)] = []
    private var bokehLights: [(node: SKSpriteNode, baseAlpha: CGFloat, speed: CGFloat, phase: CGFloat)] = []
    private var indoorMotes: [(node: SKSpriteNode, baseX: CGFloat, vy: CGFloat, phase: CGFloat)] = []
    private var fireGlow: SKSpriteNode?
    private var santaCooldown: CGFloat = 1.6
    private var santaDirection: CGFloat = 1
    private var sleighNode: SleighFlightNode?
    private var softTex: SKTexture?
    private var crystalTex: SKTexture?
    var clockClearance: CGFloat = 0

    override func didMove(to view: SKView) {
        backgroundColor = NSColor(srgbRed: 0.035, green: 0.075, blue: 0.14, alpha: 1)
        softTex = makeSoftRadialTexture()
        crystalTex = makeCrystalFlakeTexture()
        if let backdrop = buildCozyHomeBackdrop() { buildWarmBokehAndFireGlow(on: backdrop) }
        buildCozySnowAndMotes()
    }

    private func makeSoftRadialTexture() -> SKTexture {
        let s = 64
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let cols = [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0.44),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.36, 1]) {
                let c = CGPoint(x: rect.midX, y: rect.midY)
                ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: rect.width * 0.5, options: [])
            }
            return true
        }
        return SKTexture(image: img)
    }

    private func makeCrystalFlakeTexture() -> SKTexture {
        let s: CGFloat = 48
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: s * 0.5, y: s * 0.5)
            ctx.setStrokeColor(CGColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 0.92))
            ctx.setLineCap(.round)
            for i in 0..<6 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * (.pi / 3.0))
                ctx.setLineWidth(1.8)
                ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: 0, y: 18)); ctx.strokePath()
                ctx.setLineWidth(1.3)
                ctx.move(to: CGPoint(x: 0, y: 10)); ctx.addLine(to: CGPoint(x: -5.5, y: 14.5))
                ctx.move(to: CGPoint(x: 0, y: 10)); ctx.addLine(to: CGPoint(x: 5.5, y: 14.5))
                ctx.strokePath()
                ctx.restoreGState()
            }
            return true
        }
        return SKTexture(image: img)
    }

    private func buildCozyHomeBackdrop() -> SKSpriteNode? {
        let packaged = SnowTaleResources.directory.appendingPathComponent("screensaver_bg.jpg")
        let checkout = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("assets/screensaver_bg.jpg")
        guard let img = NSImage(contentsOf: packaged) ?? checkout.flatMap({ NSImage(contentsOf: $0) }) else { return nil }

        let backdrop = SKSpriteNode(texture: SKTexture(image: img))
        let fill = max(size.width / max(1, img.size.width), size.height / max(1, img.size.height))
        backdrop.size = CGSize(width: img.size.width * fill, height: img.size.height * fill)
        backdrop.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        backdrop.zPosition = 0
        addChild(backdrop)
        backdrop.run(.repeatForever(.sequence([
            .scale(to: 1.035, duration: 28),
            .scale(to: 1, duration: 28),
        ])))
        return backdrop
    }

    private func buildWarmBokehAndFireGlow(on backdrop: SKSpriteNode) {
        guard let st = softTex else { return }

        // Anchor the glow to the photographed fireplace and lights through crops and camera movement.
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: (x - 0.5) * backdrop.size.width, y: (y - 0.5) * backdrop.size.height)
        }

        let fg = SKSpriteNode(texture: st)
        fg.size = CGSize(width: backdrop.size.width * 0.12, height: backdrop.size.height * 0.19)
        fg.position = point(0.174, 0.37)
        fg.color = NSColor(srgbRed: 1, green: 0.48, blue: 0.20, alpha: 1)
        fg.colorBlendFactor = 1
        fg.blendMode = .add
        fg.alpha = 0.16
        fg.zPosition = 4
        backdrop.addChild(fg)
        fireGlow = fg

        let spots: [(CGFloat, CGFloat, CGFloat)] = [
            (0.77, 0.73, 34), (0.85, 0.64, 42), (0.75, 0.52, 36),
            (0.82, 0.44, 44), (0.73, 0.40, 38), (0.90, 0.37, 42),
        ]
        for (index, spot) in spots.enumerated() {
            let orb = SKSpriteNode(texture: st)
            let diameter = spot.2 * min(1.2, backdrop.size.height / 900)
            orb.size = CGSize(width: diameter, height: diameter)
            orb.position = point(spot.0, spot.1)
            orb.color = NSColor(srgbRed: 1, green: 0.82, blue: 0.44, alpha: 1)
            orb.colorBlendFactor = 1
            orb.blendMode = .add
            orb.alpha = 0.17
            orb.zPosition = 5
            backdrop.addChild(orb)
            bokehLights.append((orb, 0.17, 1.3 + CGFloat(index % 4) * 0.4, CGFloat(index) * 1.1))
        }
    }

    private func buildCozySnowAndMotes() {
        guard let st = softTex else { return }
        // 梦幻微光尘粒 + 轻柔前景漂浮雪花
        for i in 0..<24 {
            let m = SKSpriteNode(texture: st)
            let sz = CGFloat.random(in: 4.5...11.0)
            m.size = CGSize(width: sz, height: sz)
            m.color = i % 2 == 0 ? NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.58, alpha: 1)
                                 : NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.38, alpha: 1)
            m.colorBlendFactor = 1.0; m.blendMode = .add
            m.alpha = CGFloat.random(in: 0.16...0.40)
            let bx = CGFloat.random(in: size.width * 0.05...size.width * 0.95)
            m.position = CGPoint(x: bx, y: CGFloat.random(in: size.height * 0.08...size.height * 0.88))
            m.zPosition = 12
            addChild(m)
            indoorMotes.append((m, bx, CGFloat.random(in: 6...15), CGFloat.random(in: 0...6.28)))
        }
        // 柔和飘雪与六瓣晶花点缀
        for i in 0..<64 {
            let layer = i % 3
            let sz: CGFloat = layer == 0 ? CGFloat.random(in: 2.5...4.5) : (layer == 1 ? CGFloat.random(in: 5.0...8.0) : CGFloat.random(in: 10...16))
            let sp = SKSpriteNode(texture: st)
            sp.size = CGSize(width: sz, height: sz)
            sp.alpha = layer == 0 ? CGFloat.random(in: 0.18...0.36) : (layer == 1 ? CGFloat.random(in: 0.28...0.52) : CGFloat.random(in: 0.10...0.20))
            sp.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height))
            sp.zPosition = 15 + CGFloat(layer)
            addChild(sp)
            flakes.append((sp, CGFloat.random(in: 16...44), CGFloat.random(in: 8...20), CGFloat.random(in: 0...6.28), 0))
        }
        if let ct = crystalTex {
            for _ in 0..<14 {
                let sz = CGFloat.random(in: 11...18)
                let sp = SKSpriteNode(texture: ct)
                sp.size = CGSize(width: sz, height: sz)
                sp.alpha = CGFloat.random(in: 0.24...0.46)
                sp.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height))
                sp.zPosition = 18
                addChild(sp)
                flakes.append((sp, CGFloat.random(in: 20...34), CGFloat.random(in: 10...22), CGFloat.random(in: 0...6.28), CGFloat.random(in: -0.8...0.8)))
            }
        }
    }

    private func spawnSantaSleigh() {
        guard sleighNode == nil,
              let flight = SleighFlightNode.make(withSanta: true, stage: .screensaver, viewport: size,
                                                 altitude: size.height * CGFloat.random(in: 0.50...0.54),
                                                 direction: santaDirection,
                                                 topInset: min(clockClearance + 20, size.height * 0.72)) else { return }
        santaDirection = -santaDirection
        sleighNode = flight
        flight.zPosition = 14
        flight.fly(in: self, duration: 11) { [weak self, weak flight] in
            if let self, let flight, self.sleighNode === flight { self.sleighNode = nil }
        }
    }

    override func update(_ currentTime: TimeInterval) {
        if lastT == 0 { lastT = currentTime }
        let dt = CGFloat(max(0, min(currentTime - lastT, 1.0 / 12.0)))
        lastT = currentTime
        t += dt

        fireGlow?.alpha = 0.16 + 0.08 * sin(t * 6.2) + 0.03 * cos(t * 10.4)
        for l in bokehLights {
            l.node.alpha = l.baseAlpha * (0.55 + 0.52 * sin(t * l.speed + l.phase))
        }
        for m in indoorMotes {
            var p = m.node.position
            p.y += m.vy * dt
            p.x = m.baseX + sin(t * 0.75 + m.phase) * 18
            if p.y > size.height * 0.92 { p.y = size.height * 0.08 }
            m.node.position = p
        }
        for f in flakes {
            var pos = f.node.position
            pos.y -= f.vy * dt
            pos.x += (sin(t * 0.75 + f.phase) * f.drift + 6) * dt
            if pos.y < -22 { pos.y = size.height + 22; pos.x = CGFloat.random(in: 0...size.width) }
            if pos.x > size.width + 22 { pos.x = -22 }
            f.node.position = pos
            if f.rotSpd != 0 { f.node.zRotation += f.rotSpd * dt }
        }
        if sleighNode == nil {
            santaCooldown -= dt
            if santaCooldown <= 0 {
                santaCooldown = CGFloat.random(in: 15...22)
                spawnSantaSleigh()
            }
        }
        (view as? OverlaySKView)?.setFrameActivity(sleighNode == nil ? .ambient : .animation)
    }
}

/// 现代 macOS Sonoma / Sequoia 锁屏风格大号圆润粗体时钟 + 磨砂琉璃圣诞倒计时胶囊
final class AuroraClockOverlayView: NSView {
    private let topVignette = CAGradientLayer()
    private let topStack = NSStackView()
    private let dateLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let festivePill = NSView()
    private let festiveLabel = NSTextField(labelWithString: "")
    private let subLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: L10n.text("saver.exitHint"))
    var onClockLayout: ((CGFloat) -> Void)?
    private let clockShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 0.48)
        s.shadowBlurRadius = 24
        s.shadowOffset = NSSize(width: 0, height: -5)
        return s
    }()

    private let timeFmt: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeStyle = .short
        return formatter
    }()
    private let dateFmt: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.setLocalizedDateFormatFromTemplate("MMMMdEEEE")
        return formatter
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        topVignette.colors = [
            NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.46).cgColor,
            NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.14).cgColor,
            NSColor.clear.cgColor,
        ]
        topVignette.locations = [0.0, 0.55, 1.0]
        topVignette.startPoint = CGPoint(x: 0.5, y: 1.0)
        topVignette.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.addSublayer(topVignette)

        let dateDesc = NSFont.systemFont(ofSize: 25, weight: .semibold).fontDescriptor.withDesign(.rounded)
        dateLabel.font = dateDesc.flatMap { NSFont(descriptor: $0, size: 25) } ?? .systemFont(ofSize: 25, weight: .semibold)
        dateLabel.alignment = .center
        dateLabel.translatesAutoresizingMaskIntoConstraints = false

        let timeDesc = NSFont.systemFont(ofSize: 138, weight: .bold).fontDescriptor.withDesign(.rounded)
        let timeFont = timeDesc.flatMap { NSFont(descriptor: $0, size: 138) } ?? .systemFont(ofSize: 138, weight: .bold)
        timeLabel.font = timeFont
        timeLabel.alignment = .center
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        festivePill.wantsLayer = true
        festivePill.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.05, alpha: 0.48).cgColor
        festivePill.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.54, alpha: 0.38).cgColor
        festivePill.layer?.borderWidth = 1.0
        festivePill.layer?.cornerRadius = 15
        festivePill.translatesAutoresizingMaskIntoConstraints = false

        let pillFontDesc = NSFont.systemFont(ofSize: 13.5, weight: .medium).fontDescriptor.withDesign(.rounded)
        festiveLabel.font = pillFontDesc.flatMap { NSFont(descriptor: $0, size: 13.5) } ?? .systemFont(ofSize: 13.5, weight: .medium)
        festiveLabel.alignment = .center
        festiveLabel.translatesAutoresizingMaskIntoConstraints = false
        festivePill.addSubview(festiveLabel)
        NSLayoutConstraint.activate([
            festiveLabel.leadingAnchor.constraint(equalTo: festivePill.leadingAnchor, constant: 16),
            festiveLabel.trailingAnchor.constraint(equalTo: festivePill.trailingAnchor, constant: -16),
            festiveLabel.topAnchor.constraint(equalTo: festivePill.topAnchor, constant: 6),
            festiveLabel.bottomAnchor.constraint(equalTo: festivePill.bottomAnchor, constant: -6),
        ])

        subLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        subLabel.alignment = .center
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.font = .systemFont(ofSize: 12, weight: .regular)
        hintLabel.textColor = NSColor(calibratedWhite: 1.0, alpha: 0.46)
        hintLabel.alignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        for view in [dateLabel, timeLabel, festivePill, subLabel] {
            topStack.addArrangedSubview(view)
        }
        topStack.orientation = .vertical
        topStack.alignment = .centerX
        topStack.spacing = -4
        topStack.setCustomSpacing(8, after: timeLabel)
        topStack.setCustomSpacing(8, after: festivePill)
        topStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topStack)
        addSubview(hintLabel)

        NSLayoutConstraint.activate([
            topStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            topStack.topAnchor.constraint(equalTo: topAnchor, constant: 72),
            hintLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = bounds.height * 0.42
        topVignette.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
        onClockLayout?(bounds.maxY - topStack.frame.minY)
    }

    private static func christmasCountdownText(for now: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        let month = comps.month ?? 12
        let day = comps.day ?? 1
        if month == 12 && day == 24 { return L10n.text("saver.christmasEve") }
        if month == 12 && day == 25 { return L10n.text("saver.christmas") }
        let year = comps.year ?? 2026
        let targetYear = (month == 12 && day > 25) ? year + 1 : year
        var target = DateComponents(); target.year = targetYear; target.month = 12; target.day = 25
        let startToday = cal.startOfDay(for: now)
        if let xmas = cal.date(from: target),
           let days = cal.dateComponents([.day], from: startToday, to: xmas).day, days > 0 {
            return L10n.format("saver.countdown", Int64(days))
        }
        return L10n.text("saver.defaultMessage")
    }

    func refresh() {
        let now = Date()
        let dateStr = dateFmt.string(from: now)
        dateLabel.attributedStringValue = NSAttributedString(string: dateStr, attributes: [
            .font: dateLabel.font as Any,
            .foregroundColor: NSColor(calibratedWhite: 0.99, alpha: 0.94),
            .shadow: clockShadow,
            .kern: 0.6,
        ])
        let timeStr = timeFmt.string(from: now)
        timeLabel.attributedStringValue = NSAttributedString(string: timeStr, attributes: [
            .font: timeLabel.font as Any,
            .foregroundColor: NSColor(calibratedWhite: 0.99, alpha: 0.96),
            .shadow: clockShadow,
            .kern: -4.0,
        ])
        let pillStr = Self.christmasCountdownText(for: now)
        festiveLabel.attributedStringValue = NSAttributedString(string: pillStr, attributes: [
            .font: festiveLabel.font as Any,
            .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.93, blue: 0.74, alpha: 0.96),
            .kern: 0.4,
        ])
        let musicText = HolidayPlayer.shared.isPlaying ? "♫  \(HolidayPlayer.shared.currentTrack.title)" : ""
        subLabel.attributedStringValue = NSAttributedString(string: musicText, attributes: [
            .font: subLabel.font as Any,
            .foregroundColor: NSColor(calibratedRed: 0.88, green: 0.96, blue: 1.0, alpha: 0.90),
            .shadow: clockShadow,
        ])
    }
}

@MainActor final class AuroraScreensaverController {
    private var panel: NSPanel?
    private var clockOverlay: AuroraClockOverlayView?
    private var clockTimer: Timer?
    private var eventMonitors: [Any] = []
    private var startMouse = CGPoint.zero
    private var openTime: TimeInterval = 0
    private var cursorHidden = false
    private var isDismissing = false
    private var workspaceSuspended = false
    var isActive: Bool { panel != nil }
    var onActivityChanged: (() -> Void)?

    func start() {
        guard !workspaceSuspended, panel == nil, let screen = NSScreen.screens.first else { return }
        let p = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 5)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = true
        p.backgroundColor = .black
        p.alphaValue = 0

        let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let sk = OverlaySKView(frame: container.bounds)
        sk.autoresizingMask = [.width, .height]
        sk.ignoresSiblingOrder = true
        sk.applyAnimationPreferences()
        let sc = AuroraScreensaverScene(size: screen.frame.size)
        sc.scaleMode = .resizeFill
        sk.presentScene(sc)
        container.addSubview(sk)

        let overlay = AuroraClockOverlayView(frame: container.bounds)
        overlay.onClockLayout = { [weak sc] height in sc?.clockClearance = height }
        container.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: container.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        clockOverlay = overlay
        clockTimer?.invalidate()
        clockTimer = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(tickClock), userInfo: nil, repeats: true)

        p.contentView = container
        p.setFrame(screen.frame, display: true)
        sk.applyRenderBudget()
        p.orderFrontRegardless()
        panel = p
        onActivityChanged?()
        startMouse = NSEvent.mouseLocation
        openTime = CACurrentMediaTime()
        if !cursorHidden {
            NSCursor.hide()
            cursorHidden = true
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            p.animator().alphaValue = 1.0
        }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown]
        if let gm = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] ev in
            self?.handleExitEvent(ev)
        }) { eventMonitors.append(gm) }
        if let lm = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] ev in
            self?.handleExitEvent(ev)
            return nil
        }) { eventMonitors.append(lm) }
    }

    @objc private func tickClock() {
        clockOverlay?.refresh()
    }

    func applyAnimationPreferences() {
        let view = panel?.contentView?.subviews.first { $0 is OverlaySKView } as? OverlaySKView
        view?.applyAnimationPreferences()
    }

    private func handleExitEvent(_ ev: NSEvent) {
        guard CACurrentMediaTime() - openTime > 0.65 else { return }
        if ev.type == .mouseMoved {
            let cur = NSEvent.mouseLocation
            if hypot(cur.x - startMouse.x, cur.y - startMouse.y) < 16 { return }
        }
        stop()
    }

    func suspendForWorkspace() {
        workspaceSuspended = true
        if let panel { pause(panel) }
    }

    func finishWorkspaceSuspension() {
        workspaceSuspended = false
        if let panel { finishDismissal(of: panel) }
    }

    func stop() {
        guard let p = panel, !isDismissing, !workspaceSuspended else { return }
        isDismissing = true
        pause(p)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in self?.finishDismissal(of: p) }
        })
    }

    private func pause(_ p: NSPanel) {
        p.contentView?.subviews.compactMap { $0 as? SKView }.forEach { $0.isPaused = true }
        if cursorHidden {
            NSCursor.unhide()
            cursorHidden = false
        }
        clockTimer?.invalidate()
        clockTimer = nil
        clockOverlay = nil
        for monitor in eventMonitors { NSEvent.removeMonitor(monitor) }
        eventMonitors.removeAll()
    }

    private func finishDismissal(of p: NSPanel) {
        // A fade started before sleep can complete after a new panel has been opened.
        guard !workspaceSuspended, panel === p else { return }
        p.orderOut(nil)
        p.contentView?.subviews.compactMap { $0 as? SKView }.forEach { $0.presentScene(nil) }
        p.contentView = nil
        panel = nil
        isDismissing = false
        onActivityChanged?()
    }
}
