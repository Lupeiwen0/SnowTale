import Cocoa

final class SnowflakeStatusView: NSView {
    private let imgView = NSImageView()
    private var active = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let cfg = NSImage.SymbolConfiguration(pointSize: 15.5, weight: .medium)
        let img = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "SnowTale")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        imgView.image = img
        imgView.imageScaling = .scaleProportionallyDown
        imgView.wantsLayer = true
        addSubview(imgView)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let s: CGFloat = 18
        imgView.frame = NSRect(x: round((bounds.width - s) * 0.5),
                               y: round((bounds.height - s) * 0.5),
                               width: s, height: s)
        if let l = imgView.layer {
            l.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            l.position = CGPoint(x: imgView.frame.midX, y: imgView.frame.midY)
        }
    }

    func setActive(_ on: Bool, dimmed: Bool) {
        imgView.alphaValue = dimmed ? 0.42 : 1.0
        guard active != on else { return }
        active = on
        let key = "status-spin"
        imgView.layer?.removeAnimation(forKey: key)
        guard on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0
        animation.toValue = -CGFloat.pi * 2
        animation.duration = 0.9
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        imgView.layer?.add(animation, forKey: key)
    }
}

@MainActor
private final class SettingsCommand: NSObject {
    let handler: (NSControl) -> Void

    init(_ handler: @escaping (NSControl) -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: NSControl) {
        handler(sender)
    }
}

private final class SettingsGroupView: NSView {
    init(content: NSView) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.backgroundColor = NSColor.white.withAlphaComponent(isDark ? 0.05 : 0.55).cgColor
        layer?.borderColor = NSColor.black.withAlphaComponent(isDark ? 0 : 0.07).cgColor
    }
}

@MainActor
final class SnowSettingsView: NSVisualEffectView {
    static let preferredSize = NSSize(width: 396, height: 530)
    enum Page: Int { case snow, festive, music, general }

    private typealias AppAction = (AppDelegate) -> Void

    private weak var controller: AppDelegate?
    private var commands: [SettingsCommand] = []
    private var synchronizeControls: [() -> Void] = []
    private var pages: [NSScrollView] = []
    private let surfaceTint = NSView()
    private let snowflakeTile = NSView()
    private let contentArea = NSView()
    private let titleStatus = NSTextField(labelWithString: "")
    private let statusMark = NSImageView()
    private let pauseButton = NSButton(title: "", target: nil, action: nil)
    private let statsLabel = NSTextField(labelWithString: "")

    private let trackTitle = NSTextField(labelWithString: "")
    private let trackSubtitle = NSTextField(labelWithString: "")
    private let trackList = NSStackView()
    private var trackButtons: [NSButton] = []
    private let playbackButton = NSButton(title: "", target: nil, action: nil)
    private let shuffleButton = NSButton(title: "", target: nil, action: nil)
    private let volumeControl = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)

    init(controller: AppDelegate, page: Page = .snow) {
        self.controller = controller
        super.init(frame: NSRect(origin: .zero, size: Self.preferredSize))
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 21
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        surfaceTint.wantsLayer = true
        surfaceTint.frame = bounds
        surfaceTint.autoresizingMask = [.width, .height]
        addSubview(surfaceTint)

        let header = makeHeader()
        updateSurfaceColors()
        let tabs = NSSegmentedControl(labels: [L10n.text("tab.snow"), L10n.text("tab.festive"), L10n.text("tab.music"), L10n.text("tab.general")],
                                      trackingMode: .selectOne, target: self, action: #selector(changePage(_:)))
        tabs.segmentStyle = .rounded
        tabs.segmentDistribution = .fillEqually
        tabs.selectedSegment = page.rawValue
        tabs.setAccessibilityLabel(L10n.text("panel.tabs"))

        let footer = makeFooter()
        for (view, inset) in [(header, 17.0), (tabs, 17.0), (contentArea, 0), (footer, 17.0)] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
                view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            ])
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            tabs.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            tabs.heightAnchor.constraint(equalToConstant: 29),
            contentArea.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 12),
            contentArea.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -5),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])

        addPage(makeSnowPage())
        addPage(makeFestivePage())
        addPage(makeMusicPage())
        addPage(makeGeneralPage())
        changePage(tabs)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurfaceColors()
    }

    private func updateSurfaceColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            surfaceTint.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.68).cgColor
            snowflakeTile.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.13).cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.60).cgColor
        }
    }

    func refresh() {
        guard let controller else { return }
        let paused = controller.stopRequested
        titleStatus.stringValue = paused ? L10n.text("panel.status.paused") : controller.hiddenForFullscreen ? L10n.text("panel.status.fullscreen") : L10n.text("panel.status.active")
        statusMark.contentTintColor = paused ? .tertiaryLabelColor : controller.hiddenForFullscreen ? .systemOrange : .systemGreen
        pauseButton.title = paused ? L10n.text("action.resume") : L10n.text("action.pause")
        pauseButton.image = symbol(paused ? "play.fill" : "pause.fill", size: 10)
        pauseButton.setAccessibilityLabel(paused ? L10n.text("action.resumeSnow") : L10n.text("action.pauseSnow"))
        synchronizeControls.forEach { $0() }
        refreshMusic()
        refreshStats()
    }

    func refreshStats() {
        let stats = Stats.shared
        let number = IntegerFormatStyle<Int>.number.locale(L10n.locale)
        let text = L10n.format("panel.stats", stats.flakesToday.formatted(number),
                               stats.snowmenBuilt.formatted(number), stats.plowTrips.formatted(number))
        if statsLabel.stringValue != text { statsLabel.stringValue = text }
    }

    func refreshMusic() {
        let player = HolidayPlayer.shared
        trackTitle.stringValue = player.currentTrack.title
        trackSubtitle.stringValue = player.isPlaying ? L10n.format("music.nowPlaying", player.currentTrack.subtitle) : player.currentTrack.subtitle
        playbackButton.image = symbol(player.wantsPlayback ? "pause.fill" : "play.fill", size: 15)
        playbackButton.toolTip = player.wantsPlayback ? L10n.text("music.pause") : L10n.text("music.play")
        playbackButton.setAccessibilityLabel(playbackButton.toolTip)
        playbackButton.isEnabled = player.currentTrack.url != nil
        shuffleButton.state = player.isShuffle ? .on : .off
        shuffleButton.contentTintColor = player.isShuffle ? .controlAccentColor : .labelColor
        volumeControl.doubleValue = Double(player.volume)

        if trackButtons.count != player.tracks.count {
            for row in trackList.arrangedSubviews {
                trackList.removeArrangedSubview(row)
                row.removeFromSuperview()
            }
            trackButtons = player.tracks.enumerated().map { index, track in
                let button = NSButton(title: track.title, target: self, action: #selector(playTrack(_:)))
                button.tag = index
                button.isBordered = false
                button.setButtonType(.onOff)
                button.alignment = .left
                button.imagePosition = .imageLeading
                button.font = .systemFont(ofSize: 12)
                button.cell?.lineBreakMode = .byTruncatingTail
                button.toolTip = track.title
                button.isEnabled = track.url != nil
                button.heightAnchor.constraint(equalToConstant: 29).isActive = true
                append(button, to: trackList)
                return button
            }
        }
        for (index, button) in trackButtons.enumerated() {
            let selected = index == player.currentIndex
            button.state = selected ? .on : .off
            button.image = symbol(selected ? "speaker.wave.2" : "music.note", size: 11)
            button.contentTintColor = selected ? .controlAccentColor : .secondaryLabelColor
        }
    }

    @objc private func playTrack(_ sender: NSButton) {
        HolidayPlayer.shared.playTrack(at: sender.tag)
        refreshMusic()
    }

    @objc private func changePage(_ sender: NSSegmentedControl) {
        for (index, scroll) in pages.enumerated() {
            scroll.isHidden = index != sender.selectedSegment
        }
    }

    private func addPage(_ content: NSStackView) {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: contentArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: contentArea.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: contentArea.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: contentArea.bottomAnchor),
        ])

        let document = FlippedSettingsDocument()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        document.addSubview(content)
        NSLayoutConstraint.activate([
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 17),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -17),
            content.topAnchor.constraint(equalTo: document.topAnchor, constant: 1),
            content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -9),
        ])
        pages.append(scroll)
    }

    private func makeHeader() -> NSStackView {
        let icon = imageView("snowflake", size: 21, tint: .controlAccentColor)
        icon.translatesAutoresizingMaskIntoConstraints = false
        snowflakeTile.wantsLayer = true
        snowflakeTile.layer?.cornerRadius = 10
        snowflakeTile.layer?.cornerCurve = .continuous
        snowflakeTile.addSubview(icon)
        NSLayoutConstraint.activate([
            snowflakeTile.widthAnchor.constraint(equalToConstant: 36),
            snowflakeTile.heightAnchor.constraint(equalToConstant: 36),
            icon.centerXAnchor.constraint(equalTo: snowflakeTile.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: snowflakeTile.centerYAnchor),
        ])
        let name = label("SnowTale", size: 19, weight: .semibold)
        style(titleStatus, size: 11, color: .secondaryLabelColor)
        statusMark.image = symbol("circle.fill", size: 6)
        statusMark.widthAnchor.constraint(equalToConstant: 7).isActive = true
        let identity = column(spacing: 2)
        identity.addArrangedSubview(name)
        identity.addArrangedSubview(row([statusMark, titleStatus], spacing: 5))
        pauseButton.bezelStyle = .rounded
        pauseButton.imagePosition = .imageLeading
        pauseButton.controlSize = .regular
        pauseButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 70).isActive = true
        connect(pauseButton) { [weak self] _ in self?.perform { $0.togglePause() } }
        let close = button(L10n.text("panel.close"), symbol: "xmark", imageOnly: true) { $0.closeSettings() }
        close.bezelStyle = .circular
        return row([snowflakeTile, identity, spacer(), pauseButton, close], spacing: 9, minHeight: 42)
    }

    private func makeFooter() -> NSStackView {
        style(statsLabel, size: 10.5, color: .secondaryLabelColor)
        statsLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        let strip = row([imageView("chart.bar.xaxis", size: 11, tint: .secondaryLabelColor),
                         statsLabel, spacer()], spacing: 7, minHeight: 17)
        let footer = column(spacing: 7)
        append(separator(), to: footer)
        append(strip, to: footer)
        return footer
    }

    private func makeSnowPage() -> NSStackView {
        let page = column()
        append(section(L10n.text("snow.section"), [
            slider(L10n.text("snow.intensity"), range: 40...950, read: { Double(Cfg.targetFlakes) },
                   value: { Self.snowfallText(Cfg.targetFlakes) }) { $0.applySnowfall($1) },
            slider(L10n.text("snow.size"), range: 0.55...1.65, read: { Double(Cfg.flakeSizeScale) },
                   value: { Self.flakeSizeText(Cfg.flakeSizeScale) }) { $0.applyFlakeSize($1) },
            slider(L10n.text("snow.wind"), range: -1...1, read: { Double(Cfg.windBias) },
                   value: { Self.windText(Cfg.windBias) }) { $0.applyWind($1) },
            slider(L10n.text("snow.depth"), range: 10...48, read: { Double(Cfg.driftDepth) },
                   value: { L10n.format("snow.depth.value", Int64(Cfg.driftDepth.rounded())) }) { $0.applyDrift($1) },
        ]), to: page)

        append(section(L10n.text("snow.interaction"), [
            toggle(L10n.text("snow.windows"), symbol: "macwindow", read: { Cfg.snowOnWindows }) { $0.toggleSnowOnWindows() },
            toggle(L10n.text("snow.dock"), symbol: "dock.rectangle", read: { Cfg.snowOnDock }) { $0.toggleSnowOnDock() },
            toggle(L10n.text("snow.snowballs"), symbol: "snowflake", read: { Cfg.snowballsEnabled }) { $0.toggleSnowballs() },
            toggle(L10n.text("snow.autoPlow"), symbol: "sparkles", read: { Cfg.autoClear }) { $0.toggleAutoClear() },
        ]), to: page)

        let burst = button(L10n.text("snow.burst")) { $0.snowBurstNow() }
        let snowman = button(L10n.text("snow.makeSnowman")) { $0.buildSnowmanNow() }
        for (command, description) in [(burst, L10n.text("snow.burst.accessibility")),
                                       (snowman, L10n.text("snow.makeSnowman.accessibility"))] {
            command.setAccessibilityLabel(description)
            command.toolTip = description
        }
        let commands = [button(L10n.text("snow.shake")) { $0.shakeItOffNow() }, burst,
                        button(L10n.text("snow.plowNow")) { $0.sweepNow() }, snowman]
        for command in commands {
            command.controlSize = .small
            command.font = .systemFont(ofSize: 12)
        }
        let spacing: CGFloat = 6
        let contentWidth = Self.preferredSize.width - 2 * (17 + 11)
        let widest = commands.map { $0.intrinsicContentSize.width }.max() ?? 0
        let fitsOneRow = widest * CGFloat(commands.count) + spacing * CGFloat(commands.count - 1) <= contentWidth
        let commandsPerRow = fitsOneRow ? commands.count : 2
        let commandRows = stride(from: 0, to: commands.count, by: commandsPerRow).map { index in
            let controls = row(Array(commands[index..<min(index + commandsPerRow, commands.count)]),
                               spacing: spacing, minHeight: 30)
            controls.distribution = .fillEqually
            return controls
        }
        append(section(L10n.text("snow.actions"), commandRows), to: page)

        append(section(L10n.text("plow.section"), [
            choice(L10n.text("plow.style"), options: [L10n.text("plow.style.yellow"), L10n.text("plow.style.red"), L10n.text("plow.style.gingerbread"), L10n.text("plow.style.ice")],
                   read: { Cfg.plowStyle }) { $0.selectPlowStyle($1) },
            toggle(L10n.text("plow.preview"), read: { Cfg.plowLivePreview }) { $0.togglePlowLivePreview() },
            slider(L10n.text("plow.speed"), range: 0.5...2.2, read: { Double(Cfg.plowSpeedScale) },
                   value: { L10n.format("plow.speed.value", Double(Cfg.plowSpeedScale)) }) { $0.applyPlowSpeed($1) },
            choice(L10n.text("plow.interval"), options: AppDelegate.sweepOptions.map { L10n.format("duration.minutes", Int64($0)) },
                   read: { AppDelegate.sweepOptions.firstIndex(of: Int(Cfg.sweepInterval) / 60) ?? 0 }) {
                $0.selectSweepInterval($1)
            },
        ]), to: page)
        return page
    }

    private func makeFestivePage() -> NSStackView {
        let page = column()
        append(section(L10n.text("lights.section"), [
            toggle(L10n.text("lights.enabled"), symbol: "lightbulb", read: { Cfg.garlandsEnabled }) { $0.toggleGarlands() },
            choice(L10n.text("lights.palette"), options: [L10n.text("lights.palette.classic"), L10n.text("lights.palette.warm"), L10n.text("lights.palette.ice"), L10n.text("lights.palette.candy")],
                   read: { Cfg.garlandPreset }) { $0.selectGarlandPreset($1) },
            slider(L10n.text("lights.speed"), range: 0...1, read: { Double(Cfg.garlandTwinkle) },
                   value: { Self.twinkleText(Cfg.garlandTwinkle) }) { $0.applyTwinkle($1) },
        ]), to: page)
        append(section(L10n.text("tree.section"), [
            toggle(L10n.text("tree.enabled"), symbol: "tree", read: { Cfg.christmasTreesEnabled }) { $0.toggleChristmasTrees() },
            choice(L10n.text("tree.placement"), options: [L10n.text("tree.placement.dock"), L10n.text("tree.placement.bottom"), L10n.text("tree.placement.both")],
                   read: { Cfg.christmasTreePlacement }) { $0.selectChristmasTreePlacement($1) },
            labeledRow(L10n.text("tree.quantity"), [
                button(L10n.text("tree.add")) { $0.addTreeNow() },
                button(L10n.text("tree.clear")) { $0.clearTreesNow() },
            ]),
        ]), to: page)
        append(section(L10n.text("sleigh.section"), [
            toggle(L10n.text("sleigh.santa"), read: { Cfg.santaWithReindeer }) { $0.toggleSantaWithReindeer() },
            toggle(L10n.text("sleigh.bells"), symbol: "bell", read: { Cfg.jingle }) { $0.toggleJingle() },
            choice(L10n.text("sleigh.interval"), options: AppDelegate.reindeerOptions.map { L10n.format("duration.minutes", Int64($0)) },
                   read: { AppDelegate.reindeerOptions.firstIndex(of: Int(Cfg.reindeerInterval) / 60) ?? 0 }) {
                $0.selectReindeerInterval($1)
            },
            labeledRow(L10n.text("sleigh.launch"), [
                button(L10n.text("sleigh.reindeer")) { $0.flyNow() },
                button(L10n.text("sleigh.launchSanta")) { $0.summonSantaNow() },
            ]),
        ]), to: page)

        let names = [L10n.text("buddy.puppy"), L10n.text("buddy.penguin"), L10n.text("buddy.reindeer"), L10n.text("buddy.gingerbread"), L10n.text("buddy.polarBear"), L10n.text("buddy.elf")]
        var buddyRows: [NSView] = [
            toggle(L10n.text("buddy.enabled"), symbol: "pawprint", read: { Cfg.dockBuddyEnabled }) { $0.toggleDockBuddy() },
        ]
        for kind in SnowScene.BuddyKind.allCases {
            buddyRows.append(buddyStepper(kind, name: names[kind.rawValue]))
        }
        append(section(L10n.text("buddy.section"), buddyRows), to: page)
        return page
    }

    private func buddyStepper(_ kind: SnowScene.BuddyKind, name: String) -> NSView {
        let count = button("0") { $0.adjustBuddy(kind, delta: -2) }
        count.isBordered = false
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let clearLabel = L10n.format("buddy.clear", name)
        count.toolTip = clearLabel
        count.setAccessibilityLabel(clearLabel)
        count.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let stepper = NSStepper()
        stepper.minValue = 0
        stepper.maxValue = 3
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.setAccessibilityLabel(L10n.format("buddy.count", name))
        connect(stepper) { [weak self] sender in
            let visibleCount = Cfg.dockBuddyEnabled ? Cfg.buddyCounts[kind.rawValue] : 0
            self?.perform { $0.adjustBuddy(kind, delta: sender.integerValue - visibleCount) }
        }
        synchronizeControls.append {
            let value = Cfg.dockBuddyEnabled ? Cfg.buddyCounts[kind.rawValue] : 0
            count.title = String(value)
            count.setAccessibilityValue(value)
            count.isEnabled = value > 0
            stepper.integerValue = value
        }
        return labeledRow(name, [count, stepper])
    }

    private func makeMusicPage() -> NSStackView {
        let page = column()
        style(trackTitle, size: 13, weight: .semibold)
        style(trackSubtitle, size: 11, color: .secondaryLabelColor)
        let info = column(spacing: 2)
        append(trackTitle, to: info)
        append(trackSubtitle, to: info)
        info.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let note = imageView("music.note", size: 20, tint: .controlAccentColor)
        note.widthAnchor.constraint(equalToConstant: 29).isActive = true
        let track = row([note, info], spacing: 8, minHeight: 51)

        let back = button(L10n.text("music.previous"), symbol: "backward.end.fill", imageOnly: true) { _ in HolidayPlayer.shared.prevTrack() }
        let next = button(L10n.text("music.next"), symbol: "forward.end.fill", imageOnly: true) { _ in HolidayPlayer.shared.nextTrack() }
        for control in [playbackButton, shuffleButton] {
            control.bezelStyle = .rounded
            control.imagePosition = .imageOnly
            control.widthAnchor.constraint(equalToConstant: 39).isActive = true
        }
        playbackButton.toolTip = L10n.text("music.play")
        shuffleButton.image = symbol("shuffle")
        shuffleButton.toolTip = L10n.text("music.shuffle")
        shuffleButton.setAccessibilityLabel(L10n.text("music.shuffle"))
        shuffleButton.setButtonType(.pushOnPushOff)
        connect(playbackButton) { [weak self] _ in
            HolidayPlayer.shared.togglePlay()
            self?.refreshMusic()
        }
        connect(shuffleButton) { [weak self] _ in self?.perform { $0.toggleShuffle() } }
        let left = spacer()
        let right = spacer()
        let transport = row([left, back, playbackButton, next, shuffleButton, right], spacing: 8, minHeight: 38)
        left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true

        volumeControl.isContinuous = true
        volumeControl.setAccessibilityLabel(L10n.text("music.volume"))
        volumeControl.setContentHuggingPriority(.defaultLow, for: .horizontal)
        connect(volumeControl) { HolidayPlayer.shared.volume = Float($0.doubleValue) }
        let volume = row([imageView("speaker", size: 12, tint: .secondaryLabelColor), volumeControl,
                          imageView("speaker.wave.3", size: 12, tint: .secondaryLabelColor)],
                         spacing: 9, minHeight: 33)
        append(section(L10n.text("music.controls"), [track, transport, volume]), to: page)

        trackList.orientation = .vertical
        trackList.alignment = .leading
        trackList.spacing = 1
        trackList.translatesAutoresizingMaskIntoConstraints = false
        append(section(L10n.text("music.playlist"), [trackList]), to: page)
        let actions = row([button(L10n.text("music.import"), symbol: "plus") { $0.importLocalMusic() },
                           spacer(), button(L10n.text("music.credits")) { $0.showMusicCredits() }], minHeight: 29)
        append(actions, to: page)
        return page
    }

    private func makeGeneralPage() -> NSStackView {
        let page = column()
        let languages = L10n.availableLanguages
        let languageNames = languages.map { Locale(identifier: $0).localizedString(forIdentifier: $0) ?? $0 }
        let languagePicker = choice(L10n.text("general.language"),
                                    options: [L10n.text("general.language.system")] + languageNames,
                                    read: {
            guard let language = L10n.preferredLanguage,
                  let index = languages.firstIndex(of: language) else { return 0 }
            return index + 1
        }) { app, index in
            app.selectLanguage(index == 0 ? nil : languages[index - 1])
        }
        append(SettingsGroupView(content: languagePicker), to: page)

        let modes = FrameRateMode.allCases
        let frameRateHelp = NSTextField(wrappingLabelWithString: "")
        frameRateHelp.font = .systemFont(ofSize: 11)
        frameRateHelp.textColor = .secondaryLabelColor
        synchronizeControls.append {
            let mode = Cfg.frameRateMode
            let systemLowPower = Cfg.systemLowPower
            let ambient = Int64(mode.preferredFPS(for: .ambient, systemLowPower: systemLowPower))
            let interaction = Int64(mode.preferredFPS(for: .interaction, systemLowPower: systemLowPower))
            switch mode {
            case .automatic where Cfg.saveBattery:
                frameRateHelp.stringValue = L10n.format("general.frameRate.systemLowPower.detail", ambient, interaction)
            case .automatic:
                frameRateHelp.stringValue = L10n.format("general.frameRate.automatic.detail", ambient, interaction)
            case .lowPower:
                frameRateHelp.stringValue = L10n.format("general.frameRate.lowPower.detail", ambient, interaction)
            case .fps30, .fps60:
                frameRateHelp.stringValue = L10n.format("general.frameRate.fixed.detail", ambient)
            }
        }
        let frameRate = column(spacing: 1)
        append(choice(L10n.text("general.frameRate"),
                      options: modes.map { L10n.text("general.frameRate.\($0.rawValue)") },
                      read: { modes.firstIndex(of: Cfg.frameRateMode) ?? 0 }) { app, index in
            app.selectFrameRateMode(modes[index])
        }, to: frameRate)
        append(frameRateHelp, to: frameRate)
        append(section(L10n.text("general.display"), [
            frameRate,
            toggle(L10n.text("general.fullscreen"), symbol: "arrow.up.left.and.arrow.down.right",
                   read: { Cfg.showOverFullscreen }) { $0.toggleShowOverFullscreen() },
            toggle(L10n.text("general.dockMagnification"), symbol: "dock.rectangle",
                   read: { Cfg.dockHoverDropSnow }) { $0.toggleDockHoverDropSnow() },
        ]), to: page)

        let idleTimes = [0, 30, 60, 180, 300, 600]
        let idleTitles = idleTimes.map { seconds in
            if seconds == 0 { return L10n.text("saver.manual") }
            return seconds < 60
                ? L10n.format("duration.seconds", Int64(seconds))
                : L10n.format("duration.minutes", Int64(seconds / 60))
        }
        append(section(L10n.text("saver.section"), [
            choice(L10n.text("saver.idle"), options: idleTitles,
                   read: { idleTimes.firstIndex(of: Cfg.screensaverIdleSeconds) ?? 0 }) { app, index in
                app.setScreensaverIdleTime(idleTimes[index])
            },
            labeledRow(L10n.text("saver.cabin"), [button(L10n.text("saver.preview"), symbol: "play") { $0.startAuroraScreensaverNow() }]),
        ]), to: page)

        let dockStatus = label("", size: 11, color: .secondaryLabelColor)
        let dockAccess = button(L10n.text("general.systemSettings")) { app in
            app.scene.dockTracker.requestTrustAndOpenSettings()
            app.closeSettings()
        }
        synchronizeControls.append { [weak self] in
            guard let controller = self?.controller, let scene = controller.scene else { return }
            let active = Cfg.snowOnDock || Cfg.christmasTreesEnabled || Cfg.dockBuddyEnabled
            let estimated = scene.dockIsEstimated && !scene.dockTracker.refreshTrust()
            dockStatus.stringValue = !active ? L10n.text("general.disabled") : estimated ? L10n.text("general.dockEstimated") : L10n.text("general.dockEnabled")
            dockAccess.isHidden = !active || !estimated
        }
        append(section(L10n.text("general.app"), [
            toggle(L10n.text("general.login"), symbol: "power", read: { [weak self] in self?.controller?.loginEnabled() ?? false }) {
                $0.toggleLogin()
            },
            labeledRow(L10n.text("general.dockPrecision"), [dockStatus, dockAccess]),
        ]), to: page)
        append(row([spacer(), button(L10n.text("action.quit")) { $0.quitApp() }], minHeight: 30), to: page)
        return page
    }

    private func perform(_ action: AppAction) {
        guard let controller else { return }
        action(controller)
        refresh()
    }

    private func connect<Control: NSControl>(_ control: Control, _ action: @escaping (Control) -> Void) {
        let command = SettingsCommand { sender in
            if let typed = sender as? Control { action(typed) }
        }
        commands.append(command)
        control.target = command
        control.action = #selector(SettingsCommand.invoke(_:))
    }

    private func button(_ text: String, symbol name: String? = nil, imageOnly: Bool = false,
                        action: @escaping AppAction) -> NSButton {
        let control = NSButton(title: imageOnly ? "" : text, target: nil, action: nil)
        control.bezelStyle = .rounded
        if let name {
            control.image = symbol(name, size: 11)
            control.imagePosition = imageOnly ? .imageOnly : .imageLeading
        }
        if imageOnly {
            control.toolTip = text
            control.setAccessibilityLabel(text)
        }
        connect(control) { [weak self] _ in self?.perform(action) }
        return control
    }

    private func toggle(_ text: String, symbol name: String? = nil, read: @escaping () -> Bool,
                        action: @escaping AppAction) -> NSView {
        let control = NSSwitch()
        control.controlSize = .small
        control.setAccessibilityLabel(text)
        connect(control) { [weak self] _ in self?.perform(action) }
        synchronizeControls.append { control.state = read() ? .on : .off }
        return labeledRow(text, [control], symbol: name)
    }

    private func choice(_ text: String, options: [String], read: @escaping () -> Int,
                        action: @escaping (AppDelegate, Int) -> Void) -> NSView {
        let control = NSPopUpButton(frame: .zero, pullsDown: false)
        control.controlSize = .regular
        control.addItems(withTitles: options)
        control.setAccessibilityLabel(text)
        connect(control) { [weak self] sender in
            guard sender.indexOfSelectedItem >= 0 else { return }
            self?.perform { action($0, sender.indexOfSelectedItem) }
        }
        synchronizeControls.append { control.selectItem(at: read()) }
        return labeledRow(text, [control])
    }

    private func slider(_ text: String, range: ClosedRange<Double>, read: @escaping () -> Double,
                        value: @escaping () -> String, action: @escaping (AppDelegate, Double) -> Void) -> NSView {
        let control = NSSlider(value: read(), minValue: range.lowerBound, maxValue: range.upperBound,
                               target: nil, action: nil)
        control.isContinuous = true
        control.setAccessibilityLabel(text)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let name = label(text)
        name.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true
        let detail = label(value(), size: 11, color: .secondaryLabelColor)
        detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        detail.alignment = .right
        detail.widthAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
        let synchronize = {
            control.doubleValue = read()
            detail.stringValue = value()
        }
        synchronizeControls.append(synchronize)
        connect(control) { [weak self] sender in
            guard let controller = self?.controller else { return }
            action(controller, sender.doubleValue)
            // Avoid advancing the native tracking thumb while the user is dragging.
            detail.stringValue = value()
        }
        return row([name, control, detail], spacing: 10, minHeight: 30)
    }

    private func section(_ title: String, _ rows: [NSView]) -> NSStackView {
        let elements = column(spacing: 0)
        for (index, content) in rows.enumerated() {
            if index > 0 { append(separator(), to: elements) }
            append(content, to: elements)
        }
        let titleLabel = label(title, size: 11.5, weight: .semibold, color: .secondaryLabelColor)
        let group = column(spacing: 6)
        append(titleLabel, to: group)
        append(SettingsGroupView(content: elements), to: group)
        return group
    }

    private func labeledRow(_ title: String, _ controls: [NSView], symbol name: String? = nil) -> NSStackView {
        var views: [NSView] = []
        if let name {
            let icon = imageView(name, size: 12, tint: .secondaryLabelColor)
            icon.widthAnchor.constraint(equalToConstant: 17).isActive = true
            views.append(icon)
        }
        return row(views + [label(title), spacer()] + controls, spacing: 7, minHeight: 30)
    }

    private func column(spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func append(_ view: NSView, to stack: NSStackView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func row(_ views: [NSView], spacing: CGFloat = 8, minHeight: CGFloat = 0) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        if minHeight > 0 { stack.heightAnchor.constraint(greaterThanOrEqualToConstant: minHeight).isActive = true }
        return stack
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        style(label, size: size, weight: weight, color: color)
        return label
    }

    private func style(_ label: NSTextField, size: CGFloat, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor) {
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
    }

    private func symbol(_ name: String, size: CGFloat = 13) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    private func imageView(_ name: String, size: CGFloat, tint: NSColor) -> NSImageView {
        let view = NSImageView()
        view.image = symbol(name, size: size)
        view.contentTintColor = tint
        return view
    }

    private static func snowfallText(_ count: Int) -> String {
        switch count {
        case ..<140: return L10n.text("snow.intensity.flurries")
        case ..<280: return L10n.text("snow.intensity.light")
        case ..<460: return L10n.text("snow.intensity.medium")
        case ..<700: return L10n.text("snow.intensity.heavy")
        default: return L10n.text("snow.intensity.blizzard")
        }
    }

    private static func flakeSizeText(_ size: CGFloat) -> String {
        switch size {
        case ..<0.75: return L10n.text("snow.size.fine")
        case ..<0.95: return L10n.text("snow.size.light")
        case ..<1.18: return L10n.text("snow.size.medium")
        case ..<1.42: return L10n.text("snow.size.fluffy")
        default: return L10n.text("snow.size.large")
        }
    }

    private static func windText(_ wind: CGFloat) -> String {
        if abs(wind) < 0.08 { return L10n.text("snow.wind.calm") }
        if wind < 0 { return L10n.text(wind < -0.55 ? "snow.wind.strongLeft" : "snow.wind.left") }
        return L10n.text(wind > 0.55 ? "snow.wind.strongRight" : "snow.wind.right")
    }

    private static func twinkleText(_ speed: CGFloat) -> String {
        switch speed {
        case ..<0.25: return L10n.text("lights.speed.slow")
        case ..<0.55: return L10n.text("lights.speed.gentle")
        case ..<0.80: return L10n.text("lights.speed.lively")
        default: return L10n.text("lights.speed.fast")
        }
    }
}

private final class FlippedSettingsDocument: NSView {
    override var isFlipped: Bool { true }
}
