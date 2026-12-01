import Cocoa
import SpriteKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: OverlayWindow!
    var scene: SnowScene!
    var statusItem: NSStatusItem!
    var statusIconView: SnowflakeStatusView?
    var settingsPanel: SettingsPanel?
    var globalClickMonitor: Any?
    var localEventMonitor: Any?
    var statsTimer: Timer?
    var fullscreenTimer: Timer?
    var idleTimer: Timer?
    let auroraSaver = AuroraScreensaverController()
    var hiddenForFullscreen = false
    var stopRequested = false
    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")
    private var workspaceSuspended = false
    private var workspaceRecovery: Task<Void, Never>?
    private var workspaceResumedAt: CFTimeInterval?
    private var canRenderDesktop: Bool {
        !stopRequested && !hiddenForFullscreen && !workspaceSuspended && !auroraSaver.isActive
    }
    private var lastStatusClickT: TimeInterval = 0
    private var speedPreviewTimer: Timer?
    nonisolated static let loginLabel = "com.snowtale.desktop"

    static let reindeerOptions = [1, 5, 10, 30]
    static let sweepOptions = [1, 3, 5, 10]
    private var settingsContent: SnowSettingsView? { settingsPanel?.contentView as? SnowSettingsView }

    nonisolated var loginPlistURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        return dir.appendingPathComponent("\(AppDelegate.loginLabel).plist")
    }

    nonisolated func loginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: loginPlistURL.path)
    }

    nonisolated func setLogin(_ on: Bool) {
        let fm = FileManager.default
        let plist = loginPlistURL
        if on {
            try? fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            let exe = Bundle.main.executablePath ?? ""
            let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
            	<key>Label</key>
            	<string>\(AppDelegate.loginLabel)</string>
            	<key>ProgramArguments</key>
            	<array>
            		<string>\(xmlEscaped(exe))</string>
            	</array>
            	<key>RunAtLoad</key>
            	<true/>
            	<key>KeepAlive</key>
            	<false/>
            	<key>LimitLoadToSessionType</key>
            	<string>Aqua</string>
            </dict>
            </plist>
            """
            try? xml.write(to: plist, atomically: true, encoding: .utf8)
            launchctl(["enable", "gui/\(getuid())/\(AppDelegate.loginLabel)"])
            launchctl(["bootstrap", "gui/\(getuid())", plist.path])
        } else {
            launchctl(["disable", "gui/\(getuid())/\(AppDelegate.loginLabel)"])
            try? fm.removeItem(at: plist)
        }
    }

    nonisolated func xmlEscaped(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    nonisolated func launchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit() } catch {}
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let initialFrame = NSScreen.screens.first?.frame ?? .zero
        window = OverlayWindow(contentRect: initialFrame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        scene = SnowScene(size: initialFrame.size)
        scene.scaleMode = .resizeFill
        scene.onFullscreenChange = { [weak self] isFS in
            self?.handleFullscreenState(isFS)
        }
        scene.onDockStatusChange = { [weak self] in
            if self?.settingsShown == true { self?.refreshSettingsView() }
        }
        HolidayPlayer.shared.onStateChange = { [weak self] in
            if self?.settingsShown == true { self?.refreshMusicUI() }
        }

        setupStatusItem()
        auroraSaver.onActivityChanged = { [weak self] in self?.syncDesktopRendering() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(systemPowerModeChanged),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(self, selector: #selector(workspaceStateChanged(_:)), name: name, object: nil)
        }
        for name in [Self.screenLocked, Self.screenUnlocked] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(workspaceStateChanged(_:)),
                                                                 name: name, object: nil, suspensionBehavior: .deliverImmediately)
        }
        ws.addObserver(self, selector: #selector(spaceChanged),
                       name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        setScreensaverIdleTime(Cfg.screensaverIdleSeconds)

        if availableWorkspaceScreen() != nil {
            syncDesktopRendering()
        } else {
            suspendWorkspace()
            scheduleWorkspaceRecovery()
        }
    }

    func setScreensaverIdleTime(_ seconds: Int) {
        Cfg.screensaverIdleSeconds = seconds
        idleTimer?.invalidate()
        idleTimer = nil
        guard seconds > 0 else { return }
        let timer = Timer.scheduledTimer(timeInterval: 5, target: self,
                                         selector: #selector(checkIdleScreensaver), userInfo: nil, repeats: true)
        timer.tolerance = 1
        idleTimer = timer
    }

    @objc func checkIdleScreensaver() {
        let delay = TimeInterval(Cfg.screensaverIdleSeconds)
        guard delay > 0, !auroraSaver.isActive, !workspaceSuspended else { return }
        if let workspaceResumedAt, CACurrentMediaTime() - workspaceResumedAt < delay { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle >= delay {
            closeSettings()
            auroraSaver.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        workspaceRecovery?.cancel()
        Stats.shared.flush()
    }

    @objc func spaceChanged() {
        scene.noteSpaceChange()
        if canRenderDesktop { window.orderFrontRegardless() }
    }

    @objc private func workspaceStateChanged(_ notification: Notification) {
        // The power and distributed notification centers can deliver during a display transition.
        let name = notification.name
        DispatchQueue.main.async { [weak self] in self?.applyWorkspaceEvent(name) }
    }

    private func applyWorkspaceEvent(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
             NSWorkspace.sessionDidResignActiveNotification, Self.screenLocked,
             NSWorkspace.didWakeNotification:
            suspendWorkspace()
        case NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
             Self.screenUnlocked:
            break
        default:
            return
        }
        scheduleWorkspaceRecovery()
    }

    private func suspendWorkspace() {
        guard !workspaceSuspended else { return }
        workspaceSuspended = true
        (window.contentView as? SKView)?.isPaused = true
        auroraSaver.suspendForWorkspace()
        HolidayPlayer.shared.suspendForWorkspace()
        refreshStatusTitle()
    }

    private func availableWorkspaceScreen() -> NSScreen? {
        guard let screen = NSScreen.screens.first,
              let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              CGDisplayIsActive(display.uint32Value) != 0, CGDisplayIsAsleep(display.uint32Value) == 0,
              let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey] as? Bool != false,
              session[kCGSessionLoginDoneKey] as? Bool != false else { return nil }
        // The lock flag is optional. Lock/unlock notifications prompt recovery to recheck the session.
        return session["CGSSessionScreenIsLocked"] as? Bool == true ? nil : screen
    }

    private func scheduleWorkspaceRecovery() {
        guard workspaceSuspended else { return }
        workspaceRecovery?.cancel()
        workspaceRecovery = Task { [weak self] in
            var delay: Duration = .milliseconds(500)
            while !Task.isCancelled {
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled else { return }
                if self?.restoreWorkspaceIfReady() != false { return }
                delay = .seconds(2)
            }
        }
    }

    private func restoreWorkspaceIfReady() -> Bool {
        guard let screen = availableWorkspaceScreen() else { return false }

        closeSettings()
        // Release stale drawables only after the display and console session are available.
        removeDesktopView()
        auroraSaver.finishWorkspaceSuspension()
        window.setFrame(screen.frame, display: false)
        scene.noteSpaceChange()
        workspaceResumedAt = CACurrentMediaTime()
        workspaceSuspended = false
        workspaceRecovery = nil
        refreshSystemPowerMode()
        handleFullscreenState(!Cfg.showOverFullscreen && !stopRequested && detectFullscreenWindow())
        syncDesktopRendering()
        HolidayPlayer.shared.resumeAfterWorkspaceSuspension()
        return true
    }

    private func syncDesktopRendering() {
        guard !workspaceSuspended else { return }
        if canRenderDesktop {
            if let view = window.contentView as? SKView {
                if view.isPaused {
                    scene.lastT = 0
                    view.isPaused = false
                    (view as? OverlaySKView)?.applyRenderBudget()
                }
            } else {
                installDesktopView()
            }
            if !window.isVisible { window.orderFrontRegardless() }
        } else {
            (window.contentView as? SKView)?.isPaused = true
            window.ignoresMouseEvents = true
            if window.isVisible { window.orderOut(nil) }
            releaseDesktopViewIfHidden()
        }
        refreshStatusTitle()
    }

    private func installDesktopView() {
        let view = OverlaySKView(frame: NSRect(origin: .zero, size: window.frame.size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        scene.lastT = 0
        window.contentView = view
        view.presentScene(scene)
        view.applyAnimationPreferences()
    }

    private func releaseDesktopViewIfHidden() {
        guard let view = window.contentView as? SKView else { return }
        // A fullscreen transition can be detected from within the SpriteKit update callback.
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view, !self.workspaceSuspended, !self.canRenderDesktop,
                  self.window.contentView === view else { return }
            self.removeDesktopView()
        }
    }

    private func removeDesktopView() {
        guard let view = window.contentView as? SKView else { return }
        view.isPaused = true
        view.presentScene(nil)
        window.contentView = nil
        // SpriteKit can reset the scene's pause flag when detaching its view.
        scene.isPaused = stopRequested
    }

    func handleFullscreenState(_ isFullscreen: Bool) {
        let hide = !Cfg.showOverFullscreen && isFullscreen && !stopRequested
        guard hiddenForFullscreen != hide else { return }
        hiddenForFullscreen = hide
        if hide { startFullscreenMonitor() } else { stopFullscreenMonitor() }
        syncDesktopRendering()
        if settingsShown { refreshSettingsView() }
    }

    func startFullscreenMonitor() {
        fullscreenTimer?.invalidate()
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.workspaceSuspended, !self.auroraSaver.isActive else { return }
                let fs = self.detectFullscreenWindow()
                if !fs || Cfg.showOverFullscreen {
                    self.handleFullscreenState(fs)
                }
            }
        }
    }

    func stopFullscreenMonitor() {
        fullscreenTimer?.invalidate()
        fullscreenTimer = nil
    }

    func detectFullscreenWindow() -> Bool {
        let myDisplay = CGDisplayBounds(CGMainDisplayID())
        let myPID = getpid()
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in info {
            guard let layerN = w[kCGWindowLayer as String] as? NSNumber, layerN.intValue == 0,
                  let pidN = w[kCGWindowOwnerPID as String] as? NSNumber, pidN.int32Value != myPID,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            if alpha < 0.05 { continue }
            if b.intersects(myDisplay), b.width >= myDisplay.width * 0.99, b.height >= myDisplay.height * 0.99 {
                let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
                if owner != "Finder" && owner != "Dock" && owner != "Wallpaper" { return true }
            }
        }
        return false
    }

    // MARK: - 菜单栏图标与设置面板

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 26)
        if let btn = statusItem.button {
            btn.title = ""
            btn.target = self
            btn.action = #selector(statusClicked)
            btn.sendAction(on: [.leftMouseDown, .rightMouseDown])
            let icon = SnowflakeStatusView(frame: btn.bounds)
            icon.autoresizingMask = [.width, .height]
            btn.addSubview(icon)
            statusIconView = icon
        }
        refreshStatusTitle()
    }

    private func makeSettingsPanel() -> SettingsPanel {
        let content = SnowSettingsView(controller: self)
        let p = SettingsPanel(contentRect: NSRect(origin: .zero, size: SnowSettingsView.preferredSize),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.becomesKeyOnlyIfNeeded = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        p.contentView = content
        p.title = L10n.text("panel.title")
        settingsPanel = p
        return p
    }

    var settingsShown: Bool { settingsPanel?.isVisible == true }

    func isPointOverSettings(_ pt: NSPoint) -> Bool {
        guard let p = settingsPanel, p.isVisible else { return false }
        return p.frame.contains(pt)
    }

    @objc func statusClicked() {
        let now = CACurrentMediaTime()
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseDown
        let isDoubleClick = (event?.clickCount ?? 1) >= 2 || (now - lastStatusClickT) < max(0.48, NSEvent.doubleClickInterval)
        if isRightClick || isDoubleClick {
            lastStatusClickT = 0
            closeSettings()
            showStatusQuickMenu()
            return
        }
        lastStatusClickT = now
        if settingsShown { closeSettings() } else { openSettings() }
    }

    func showStatusQuickMenu() {
        let menu = NSMenu()
        let pauseItem = NSMenuItem(title: stopRequested ? L10n.text("action.resumeSnow") : L10n.text("action.pauseSnow"),
                                   action: #selector(togglePause), keyEquivalent: "")
        pauseItem.image = NSImage(systemSymbolName: stopRequested ? "play.fill" : "pause.fill", accessibilityDescription: nil)
        pauseItem.target = self
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.text("action.quit"), action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let btn = self.statusItem.button else { return }
            self.statusItem.menu = menu
            btn.performClick(nil)
            self.statusItem.menu = nil
        }
    }

    func openSettings() {
        guard let button = statusItem.button, let bw = button.window else { return }
        let p = settingsPanel ?? makeSettingsPanel()
        refreshSettingsView()
        let anchor = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let preferredSize = SnowSettingsView.preferredSize
        let visibleFrame = (bw.screen ?? NSScreen.main)?.visibleFrame
        let top = min(anchor.minY, visibleFrame?.maxY ?? anchor.minY) - 6
        let availableHeight = visibleFrame.map { max(1, top - $0.minY - 6) } ?? preferredSize.height
        let availableWidth = visibleFrame.map { max(1, $0.width - 12) } ?? preferredSize.width
        let size = NSSize(width: min(preferredSize.width, availableWidth),
                          height: min(preferredSize.height, availableHeight))
        let centeredX = anchor.midX - size.width / 2
        let x = visibleFrame.map { max($0.minX + 6, min(centeredX, $0.maxX - size.width - 6)) } ?? centeredX
        p.setFrame(NSRect(x: round(x), y: round(top - size.height), width: size.width, height: size.height), display: false)

        p.makeKeyAndOrderFront(nil)
        installDismissMonitors()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.statusItem.button?.highlight(self.settingsShown)
        }
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatsLabels()
            }
        }
    }

    func closeSettings() {
        statsTimer?.invalidate()
        statsTimer = nil
        removeDismissMonitors()
        statusItem.button?.highlight(false)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.statusItem.button?.highlight(self.settingsShown)
        }
        guard let p = settingsPanel, p.isVisible else { return }
        p.orderOut(nil)
    }

    func installDismissMonitors() {
        removeDismissMonitors()
        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown) { [weak self] _ in
            guard let self = self, self.settingsShown else { return }
            self.closeSettings()
        }
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDown.union(.keyDown)) { [weak self] event in
            guard let self, self.settingsShown else { return event }
            if event.type == .keyDown {
                if event.window === self.settingsPanel && event.keyCode == 53 {
                    self.closeSettings()
                    return nil
                }
            } else if event.window === self.window {
                self.closeSettings()
            }
            return event
        }
    }

    func removeDismissMonitors() {
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localEventMonitor { NSEvent.removeMonitor(m); localEventMonitor = nil }
    }

    // MARK: - 菜单栏设置面板

    func refreshSettingsView() {
        settingsContent?.refresh()
    }

    func refreshMusicUI() {
        settingsContent?.refreshMusic()
    }

    func refreshStatsLabels() {
        settingsContent?.refreshStats()
    }

    // MARK: - 交互动作

    func applySnowfall(_ v: Double) {
        let oldSpeed = Cfg.fallSpeed
        Cfg.targetFlakes = Int(round(v))
        scene.trimFlakePool()
        scene.rescaleFlakeSpeeds(from: oldSpeed, to: Cfg.fallSpeed)
    }

    func applyFlakeSize(_ v: Double) {
        Cfg.flakeSizeScale = CGFloat(v)
    }

    func applyWind(_ raw: Double) {
        Cfg.windBias = abs(raw) < 0.05 ? 0 : CGFloat(raw)
    }

    func applyDrift(_ v: Double) {
        Cfg.driftDepth = CGFloat(round(v))
        scene.syncDriftDepth()
    }

    func applyTwinkle(_ v: Double) {
        Cfg.garlandTwinkle = CGFloat(v)
    }

    func applyPlowSpeed(_ v: Double) {
        Cfg.plowSpeedScale = CGFloat(v)
        if Cfg.plowLivePreview && !scene.isPaused {
            scene.updatePlowSpeedLive(spawnIfIdle: false)
            speedPreviewTimer?.invalidate()
            speedPreviewTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self = self, Cfg.plowLivePreview, !self.scene.isPaused else { return }
                    self.scene.updatePlowSpeedLive(spawnIfIdle: true)
                    self.refreshStatsLabels()
                }
            }
        }
    }

    func addTreeNow() {
        guard !scene.isPaused else { return }
        scene.addExtraTree()
    }

    func clearTreesNow() {
        scene.clearTreesOneByOne()
    }

    func toggleDockHoverDropSnow() {
        Cfg.dockHoverDropSnow.toggle()
    }

    func startAuroraScreensaverNow() {
        guard !workspaceSuspended else { return }
        closeSettings()
        auroraSaver.start()
    }

    func selectPlowStyle(_ idx: Int) {
        Cfg.plowStyle = max(0, min(3, idx))
        if Cfg.plowLivePreview && !scene.isPaused {
            scene.previewPlowStyle()
            refreshStatsLabels()
        }
    }

    func togglePlowLivePreview() {
        Cfg.plowLivePreview.toggle()
    }

    func toggleSantaWithReindeer() {
        Cfg.santaWithReindeer.toggle()
    }

    func toggleChristmasTrees() {
        Cfg.christmasTreesEnabled.toggle()
        scene.setChristmasTrees(Cfg.christmasTreesEnabled, placement: Cfg.christmasTreePlacement)
    }

    func selectChristmasTreePlacement(_ idx: Int) {
        Cfg.christmasTreePlacement = max(0, min(2, idx))
        scene.setChristmasTrees(true, placement: Cfg.christmasTreePlacement)
    }

    func adjustBuddy(_ kind: SnowScene.BuddyKind, delta: Int) {
        if delta < -1 {
            // 中间一键清零该角色
            let cur = Cfg.buddyCounts[kind.rawValue]
            for _ in 0..<cur { scene.adjustBuddyCount(kind: kind, delta: -1) }
        } else {
            scene.adjustBuddyCount(kind: kind, delta: delta)
        }
    }

    func toggleDockBuddy() {
        Cfg.dockBuddyEnabled.toggle()
        scene.setDockBuddyEnabled(Cfg.dockBuddyEnabled)
    }

    private func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func showMusicCredits() {
        closeSettings()
        let alert = NSAlert()
        alert.messageText = L10n.text("music.credits.title")
        alert.informativeText = HolidayPlayer.creditsText
        alert.addButton(withTitle: L10n.text("action.ok"))
        activateApp()
        alert.runModal()
    }

    func toggleShuffle() {
        HolidayPlayer.shared.isShuffle.toggle()
    }

    func importLocalMusic() {
        closeSettings()
        let panel = NSOpenPanel()
        panel.title = L10n.text("music.import.title")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]
        activateApp()
        panel.begin { res in
            if res == .OK && !panel.urls.isEmpty {
                HolidayPlayer.shared.addLocalFiles(panel.urls)
            }
        }
    }

    func toggleGarlands() {
        Cfg.garlandsEnabled.toggle()
        scene.rebuildGarlands()
    }

    func selectGarlandPreset(_ idx: Int) {
        Cfg.garlandPreset = idx
        Cfg.garlandsEnabled = true
        scene.rebuildGarlands()
    }

    func toggleSnowOnWindows() {
        let next = !Cfg.snowOnWindows
        scene.setSnowOnWindows(next)
    }

    func toggleSnowOnDock() {
        let next = !Cfg.snowOnDock
        scene.setSnowOnDock(next)
        refreshSettingsView()
    }

    func toggleAutoClear() {
        Cfg.autoClear.toggle()
    }

    func toggleSnowballs() {
        Cfg.snowballsEnabled.toggle()
    }

    func buildSnowmanNow() {
        guard !scene.isPaused else { return }
        scene.buildRandomSnowman()
        refreshStatsLabels()
    }

    func shakeItOffNow() {
        guard !scene.isPaused else { return }
        scene.shakeItOff()
    }

    func snowBurstNow() {
        guard !scene.isPaused else { return }
        scene.snowBurst()
    }

    func selectSweepInterval(_ idx: Int) {
        guard Self.sweepOptions.indices.contains(idx) else { return }
        Cfg.sweepInterval = CGFloat(Self.sweepOptions[idx] * 60)
    }

    func selectReindeerInterval(_ idx: Int) {
        guard Self.reindeerOptions.indices.contains(idx) else { return }
        Cfg.reindeerInterval = CGFloat(Self.reindeerOptions[idx] * 60)
    }

    func toggleShowOverFullscreen() {
        Cfg.showOverFullscreen.toggle()
        handleFullscreenState(!Cfg.showOverFullscreen && detectFullscreenWindow())
        scene.invalidateWindowGeometry()
    }

    func selectLanguage(_ language: String?) {
        guard L10n.selectLanguage(language), let panel = settingsPanel else { return }
        panel.title = L10n.text("panel.title")
        panel.contentView = SnowSettingsView(controller: self, page: .general)
    }

    func selectFrameRateMode(_ mode: FrameRateMode) {
        guard Cfg.frameRateMode != mode else { return }
        Cfg.frameRateMode = mode
        applyAnimationPreferences()
    }

    @objc private func systemPowerModeChanged() {
        DispatchQueue.main.async { [weak self] in self?.refreshSystemPowerMode() }
    }

    private func refreshSystemPowerMode() {
        let wasSaving = Cfg.saveBattery
        Cfg.systemLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard Cfg.saveBattery != wasSaving else { return }
        applyAnimationPreferences()
        if settingsShown { refreshSettingsView() }
    }

    private func applyAnimationPreferences() {
        scene.trimFlakePool()
        (window.contentView as? OverlaySKView)?.applyAnimationPreferences()
        auroraSaver.applyAnimationPreferences()
    }

    @objc func quitApp() {
        Stats.shared.flush()
        closeSettings()
        NSApp.terminate(nil)
    }

    @objc func toggleLogin() {
        let on = !loginEnabled()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            self.setLogin(on)
            DispatchQueue.main.async {
                self.refreshSettingsView()
            }
        }
    }

    func refreshStatusTitle() {
        statusIconView?.setActive(canRenderDesktop, dimmed: stopRequested)
    }

    @objc func togglePause() {
        stopRequested.toggle()
        scene.snowfallEnabled = !stopRequested
        scene.clearAll()
        scene.isPaused = stopRequested
        handleFullscreenState(!stopRequested && !Cfg.showOverFullscreen && detectFullscreenWindow())
        syncDesktopRendering()
        refreshSettingsView()
    }

    @objc func sweepNow() {
        guard !scene.isPaused, !scene.cleanupActive else { return }
        scene.startCleanup(force: true)
        refreshStatsLabels()
    }

    @objc func flyNow() {
        guard !scene.isPaused else { return }
        scene.startReindeer()
    }

    @objc func summonSantaNow() {
        guard !scene.isPaused else { return }
        scene.startReindeer(forceWithSanta: true)
    }

    @objc func toggleJingle() {
        Cfg.jingle.toggle()
    }

    @objc func screensChanged() {
        guard !workspaceSuspended, let screen = availableWorkspaceScreen() else {
            suspendWorkspace()
            scheduleWorkspaceRecovery()
            return
        }
        window.setFrame(screen.frame, display: false)
        scene.invalidateWindowGeometry()
        (window.contentView as? OverlaySKView)?.applyRenderBudget()
    }
}
