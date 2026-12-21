import Foundation

/// Keeps the Mac awake while it is active.
///
/// An active session owns a `caffeinate` child, which holds the idle-sleep assertions, and,
/// when lid-closed awake is wanted, a lid guard child (see `LidSleep`). Both children watch
/// Guarana's pid and clean up after themselves if it disappears.
@MainActor
final class AwakeSession {
    struct Options: Equatable, Sendable {
        var keepDisplayOn = true
        var stayAwakeWithLidClosed = false
    }

    enum Failure: LocalizedError {
        case lidSleepControlRejected
        case executableNotFound

        var errorDescription: String? {
            switch self {
            case .lidSleepControlRejected: "macOS refused to change the lid sleep setting."
            case .executableNotFound: "Guarana could not locate its own executable."
            }
        }
    }

    private(set) var options: Options

    /// Called after anything observable changes: active state, options, lid sleep.
    var onChange: (@MainActor () -> Void)?
    /// Called with the time spent awake when a session ends.
    var onEnd: (@MainActor (TimeInterval) -> Void)?
    /// Called with the length of a stretch during which lid sleep was disabled.
    var onLidAwakeEnd: (@MainActor (TimeInterval) -> Void)?

    private static let caffeinateURL = URL(fileURLWithPath: "/usr/bin/caffeinate")

    private let clock: @MainActor () -> TimeInterval
    private var caffeinate: Process?
    private var lidGuard: Process?
    private var startedAt: TimeInterval?
    private var lidAwakeSince: TimeInterval?

    /// - Parameter clock: Seconds on a clock that stops while the Mac is asleep, so that
    ///   durations measure time actually spent awake. `caffeinate` alone does not stop the
    ///   Mac sleeping when the lid closes, so wall-clock time would overstate it.
    init(
        options: Options = Options(),
        clock: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.options = options
        self.clock = clock
    }

    var isActive: Bool { startedAt != nil }
    var isLidSleepDisabled: Bool { lidGuard != nil }

    /// Time spent awake in the current session.
    var duration: TimeInterval? { startedAt.map { clock() - $0 } }
    /// Length of the current stretch with lid sleep disabled.
    var lidAwakeDuration: TimeInterval? { lidAwakeSince.map { clock() - $0 } }

    var caffeinatePID: pid_t? { caffeinate?.processIdentifier }

    // MARK: - Control

    func start() throws {
        guard !isActive else { return }

        caffeinate = try launchCaffeinate()
        startedAt = clock()
        do {
            try updateLidGuard()
        } catch {
            end(recordingSession: false)
            throw error
        }
        onChange?()
    }

    func stop() {
        end(recordingSession: true)
    }

    func toggle() throws {
        if isActive {
            stop()
        } else {
            try start()
        }
    }

    func setKeepDisplayOn(_ keepDisplayOn: Bool) throws {
        guard options.keepDisplayOn != keepDisplayOn else { return }

        options.keepDisplayOn = keepDisplayOn
        if isActive {
            // Bring up the replacement first, so there is no moment without an assertion
            // and a failure leaves the running session untouched.
            do {
                let replacement = try launchCaffeinate()
                let previous = caffeinate
                caffeinate = replacement
                terminate(previous)
            } catch {
                options.keepDisplayOn = !keepDisplayOn
                throw error
            }
        }
        onChange?()
    }

    func setStayAwakeWithLidClosed(_ stayAwake: Bool) throws {
        guard options.stayAwakeWithLidClosed != stayAwake else { return }

        options.stayAwakeWithLidClosed = stayAwake
        do {
            try updateLidGuard()
        } catch {
            options.stayAwakeWithLidClosed = !stayAwake
            throw error
        }
        onChange?()
    }

    // MARK: - Session lifecycle

    private func end(recordingSession: Bool) {
        guard let startedAt else { return }

        // Clear the state before stopping the children, so a late exit notification from
        // either of them is recognised as stale.
        let duration = clock() - startedAt
        let caffeinate = self.caffeinate
        self.startedAt = nil
        self.caffeinate = nil

        try? updateLidGuard() // Stopping the guard cannot fail.
        terminate(caffeinate)

        if recordingSession {
            onEnd?(duration)
        }
        onChange?()
    }

    /// Starts or stops the lid guard so that it runs exactly while the session is active
    /// and lid-closed awake is wanted.
    private func updateLidGuard() throws {
        let wanted = isActive && options.stayAwakeWithLidClosed

        if wanted, lidGuard == nil {
            guard let executable = Bundle.main.executableURL else { throw Failure.executableNotFound }
            guard LidSleep.setDisabled(true) else { throw Failure.lidSleepControlRejected }
            do {
                lidGuard = try launch(executable, arguments: [LidSleep.guardArgument, Self.ownPID])
            } catch {
                LidSleep.setDisabled(false)
                throw error
            }
            lidAwakeSince = clock()
        } else if !wanted, let guardProcess = lidGuard {
            let since = lidAwakeSince
            lidGuard = nil
            lidAwakeSince = nil

            terminate(guardProcess)
            // The guard restores lid sleep as it exits; make sure even if it was killed.
            LidSleep.setDisabled(false)

            if let since {
                onLidAwakeEnd?(clock() - since)
            }
        }
    }

    /// A child the session depends on went away by itself, so the session is over.
    private func childDidExit(_ pid: pid_t) {
        guard pid == caffeinate?.processIdentifier || pid == lidGuard?.processIdentifier else { return }
        end(recordingSession: true)
    }

    // MARK: - Child processes

    private static var ownPID: String { String(ProcessInfo.processInfo.processIdentifier) }

    /// `-i` holds off idle sleep, `-d` additionally keeps the display on, and `-w` makes
    /// caffeinate exit together with Guarana.
    static func caffeinateArguments(keepDisplayOn: Bool, watching pid: String) -> [String] {
        ["-i"] + (keepDisplayOn ? ["-d"] : []) + ["-w", pid]
    }

    private func launchCaffeinate() throws -> Process {
        try launch(
            Self.caffeinateURL,
            arguments: Self.caffeinateArguments(keepDisplayOn: options.keepDisplayOn, watching: Self.ownPID)
        )
    }

    private func launch(_ executable: URL, arguments: [String]) throws -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            let pid = finished.processIdentifier
            Task { @MainActor in
                self?.childDidExit(pid)
            }
        }
        try process.run()
        return process
    }

    /// Stops a child this session no longer wants, without treating its exit as a failure.
    private func terminate(_ process: Process?) {
        guard let process else { return }

        process.terminationHandler = nil
        guard process.isRunning else { return }

        process.terminate()
        if !Self.waitForExit(of: process, timeout: 2) {
            kill(process.processIdentifier, SIGKILL)
            _ = Self.waitForExit(of: process, timeout: 1)
        }
    }

    /// Polls instead of calling `waitUntilExit()`, which runs the run loop and would let
    /// timers and queued callbacks in while the session is half torn down. Both children
    /// exit within milliseconds of being asked to; the timeout only bounds the wait if one
    /// is stuck.
    private static func waitForExit(of process: Process, timeout: TimeInterval) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while process.isRunning {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            usleep(2_000)
        }
        return true
    }
}
