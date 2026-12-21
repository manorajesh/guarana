import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let defaults = UserDefaults.standard
    private let stats = UsageStats()
    private let session: AwakeSession

    private var statusItem: NSStatusItem?
    private var shownStyle: StatusIcon.Style?
    private var appearanceObservation: NSKeyValueObservation?
    private var signalSources: [DispatchSourceSignal] = []
    private var progressTimer: Timer?

    override init() {
        Preferences.migrateLegacyDefaults()
        Preferences.register()
        session = AwakeSession(options: AwakeSession.Options(
            keepDisplayOn: UserDefaults.standard.bool(forKey: Preferences.Key.keepDisplayOn),
            stayAwakeWithLidClosed: LidSleep.isSupported
                && UserDefaults.standard.bool(forKey: Preferences.Key.stayAwakeWithLidClosed)
        ))
        super.init()
    }

    // MARK: - App lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        session.onChange = { [weak self] in
            self?.refreshStatusItem()
            self?.updateProgressTimer()
        }
        session.onEnd = { [weak self] duration in
            self?.stats.recordAwakeSession(duration)
        }
        session.onLidAwakeEnd = { [weak self] duration in
            self?.stats.noteLidAwake(duration)
        }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            // The red-seed icon is drawn in explicit colours, so it has to be redrawn when
            // the menu bar switches between light and dark. AppKit also sends this
            // notification while it redraws the button, so the refresh it leads to must not
            // touch the button unless something really changed (see refreshStatusItem).
            let appearanceChanged: @Sendable (NSStatusBarButton, NSKeyValueObservedChange<NSAppearance>) -> Void = {
                [weak self] _, _ in
                Task { @MainActor in
                    self?.refreshStatusItem()
                }
            }
            appearanceObservation = button.observe(\.effectiveAppearance, changeHandler: appearanceChanged)
        }
        self.statusItem = statusItem

        installSignalHandlers()
        refreshStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        progressTimer?.invalidate()
        session.stop()
    }

    private func installSignalHandlers() {
        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.session.stop()
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
            // The default action has to be disabled for the source to get a chance to run.
            signal(signalNumber, SIG_IGN)
        }
    }

    // MARK: - Status item

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            toggleSession()
        }
    }

    private func refreshStatusItem() {
        guard let button = statusItem?.button else { return }

        let style: StatusIcon.Style
        if !session.isActive {
            style = .off
        } else if session.isLidSleepDisabled {
            let appearance = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            style = .onLidAwake(darkMenuBar: appearance == .darkAqua)
        } else {
            style = .on
        }
        // Assign only on a real change: setting the image makes the button redraw, which
        // sends another appearance notification, which would bring us straight back here.
        if style != shownStyle {
            shownStyle = style
            button.image = StatusIcon.image(style)
        }
        refreshToolTip()
    }

    private func refreshToolTip() {
        guard let button = statusItem?.button else { return }

        let text = toolTip()
        if button.toolTip != text {
            button.toolTip = text
        }
    }

    private func toolTip() -> String {
        guard let duration = session.duration else { return "Guarana is off" }

        let mode = session.options.keepDisplayOn ? "display wake" : "idle wake"
        var text = "Guarana \(mode) is on for \(DurationFormat.compact(duration, showsSeconds: false))"
        if session.isLidSleepDisabled {
            text += "\nStaying awake with the lid closed"
        }
        return text
    }

    /// While a session runs, once a minute: keeps the tooltip's duration current and saves
    /// record-breaking progress, so a crash doesn't lose it.
    private func updateProgressTimer() {
        guard session.isActive != (progressTimer != nil) else { return }

        progressTimer?.invalidate()
        progressTimer = nil
        guard session.isActive else { return }

        let timer = Timer.scheduledTimer(
            timeInterval: 60,
            target: self,
            selector: #selector(noteProgress(_:)),
            userInfo: nil,
            repeats: true
        )
        timer.tolerance = 10
        progressTimer = timer
    }

    @objc private func noteProgress(_ timer: Timer) {
        refreshToolTip()
        if let duration = session.duration {
            stats.noteAwakeProgress(duration)
        }
        if let duration = session.lidAwakeDuration {
            stats.noteLidAwake(duration)
        }
    }

    // MARK: - Menu

    private func showMenu() {
        let menu = NSMenu()

        if let duration = session.duration {
            let uptimeItem = NSMenuItem(
                title: "Active: \(DurationFormat.compact(duration))", action: nil, keyEquivalent: ""
            )
            uptimeItem.isEnabled = false
            menu.addItem(uptimeItem)
            menu.addItem(.separator())
        }

        let keepDisplayOnItem = menu.addItem(
            withTitle: "Keep Display On",
            action: #selector(toggleKeepDisplayOnFromMenu(_:)),
            keyEquivalent: ""
        )
        keepDisplayOnItem.target = self
        keepDisplayOnItem.state = session.options.keepDisplayOn ? .on : .off

        if LidSleep.isSupported {
            let lidItem = menu.addItem(
                withTitle: "Stay Awake with Lid Closed",
                action: #selector(toggleStayAwakeWithLidClosedFromMenu(_:)),
                keyEquivalent: ""
            )
            lidItem.target = self
            lidItem.state = session.options.stayAwakeWithLidClosed ? .on : .off
            lidItem.toolTip = "While Guarana is on, closing the lid won't put the Mac to sleep. "
                + "Turning Guarana off or quitting it restores normal lid sleep."
        }
        menu.addItem(.separator())

        menu.addItem(
            withTitle: session.isActive ? "Turn Off" : "Turn On",
            action: #selector(toggleFromMenu(_:)),
            keyEquivalent: ""
        ).target = self
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "About Guarana",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        ).target = self
        menu.addItem(
            withTitle: "Quit",
            action: #selector(quitFromMenu(_:)),
            keyEquivalent: "q"
        ).target = self

        // Attaching the menu only for this click keeps a plain left-click free to toggle.
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func toggleFromMenu(_ sender: NSMenuItem) {
        toggleSession()
    }

    @objc private func toggleKeepDisplayOnFromMenu(_ sender: NSMenuItem) {
        let keepDisplayOn = !session.options.keepDisplayOn
        do {
            try session.setKeepDisplayOn(keepDisplayOn)
            defaults.set(keepDisplayOn, forKey: Preferences.Key.keepDisplayOn)
        } catch {
            showAlert("Could not restart caffeinate", error)
        }
    }

    @objc private func toggleStayAwakeWithLidClosedFromMenu(_ sender: NSMenuItem) {
        let stayAwake = !session.options.stayAwakeWithLidClosed
        do {
            try session.setStayAwakeWithLidClosed(stayAwake)
            defaults.set(stayAwake, forKey: Preferences.Key.stayAwakeWithLidClosed)
        } catch {
            showAlert("Could not change the lid sleep setting", error)
        }
    }

    @objc private func quitFromMenu(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }

    // MARK: - Actions

    private func toggleSession() {
        do {
            try session.toggle()
        } catch {
            showAlert("Could not keep the Mac awake", error)
        }
    }

    private func showAlert(_ message: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        // A menu bar app is never frontmost by itself; without this the alert can open
        // behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - About

    @objc private func showAbout(_ sender: NSMenuItem) {
        // Include the session in progress, which isn't in the saved stats yet.
        let current = session.duration ?? 0
        AboutPanel.show(statLines: AboutPanel.statLines(
            totalAwake: stats.totalAwake + current,
            sessions: stats.sessions + (session.isActive ? 1 : 0),
            longestAwake: max(stats.longestAwake, current),
            longestLidAwake: max(stats.longestLidAwake, session.lidAwakeDuration ?? 0)
        ))
    }
}
