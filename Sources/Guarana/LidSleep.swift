import Foundation
import IOKit
import IOKit.pwr_mgt

/// Controls whether closing the lid puts the Mac to sleep.
///
/// This is the kernel's "clamshell sleep" switch (`kPMSetClamshellSleepState`). Any user
/// process may set it, so no administrator rights are involved. Two things about it shape
/// the code below:
///
/// - The kernel does not undo it when the process that set it exits.
/// - `powerd` drives the same switch for its own purposes (for example when an external
///   display is attached or detached) and can switch it back off.
///
/// So while lid-closed awake is wanted, a small guard process holds the switch on: it
/// re-asserts it periodically and switches it off again when it is told to stop or when
/// Guarana goes away for any reason, including a crash or a force quit. This mirrors what
/// `caffeinate -w` does for the idle-sleep assertion.
enum LidSleep {
    /// `Guarana --lid-guard <pid>` runs the guard for the Guarana process `<pid>`.
    static let guardArgument = "--lid-guard"

    private static let reassertInterval: DispatchTimeInterval = .seconds(30)

    /// Whether this Mac has a lid at all.
    static let isSupported: Bool = {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(rootDomain) }

        // The kernel publishes the lid state only on Macs that have one.
        let lidState = IORegistryEntryCreateCFProperty(
            rootDomain, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0
        )
        return lidState?.takeRetainedValue() != nil
    }()

    /// Returns whether the kernel accepted the change.
    @discardableResult
    static func setDisabled(_ disabled: Bool) -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(rootDomain) }

        var connection: io_connect_t = IO_OBJECT_NULL
        guard IOServiceOpen(rootDomain, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(connection) }

        var input: [UInt64] = [disabled ? 1 : 0]
        let result = IOConnectCallMethod(
            connection, UInt32(kPMSetClamshellSleepState), &input, 1, nil, 0, nil, nil, nil, nil
        )
        return result == KERN_SUCCESS
    }

    /// Body of the guard process: keeps lid sleep disabled until it is terminated or
    /// `parentPID` exits, then restores it.
    static func runGuard(parentPID: pid_t) -> Never {
        guard setDisabled(true) else { exit(EXIT_FAILURE) }

        let restoreAndExit: @Sendable () -> Void = {
            setDisabled(false)
            exit(EXIT_SUCCESS)
        }

        var sources: [any DispatchSourceProtocol] = []

        for signalNumber in [SIGINT, SIGTERM, SIGHUP] {
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler(handler: restoreAndExit)
            source.resume()
            sources.append(source)
            // Ignore the signal only once the source is listening. One that arrives before
            // this line kills the guard outright, which Guarana cleans up after; one
            // ignored before the source existed would be lost and leave the guard running.
            signal(signalNumber, SIG_IGN)
        }

        let parent = DispatchSource.makeProcessSource(identifier: parentPID, eventMask: .exit, queue: .main)
        parent.setEventHandler(handler: restoreAndExit)
        parent.resume()
        sources.append(parent)

        let reassert = DispatchSource.makeTimerSource(queue: .main)
        reassert.schedule(deadline: .now() + reassertInterval, repeating: reassertInterval, leeway: .seconds(5))
        reassert.setEventHandler { setDisabled(true) }
        reassert.resume()
        sources.append(reassert)

        // The parent may have exited before the process source was watching for it.
        if getppid() != parentPID {
            restoreAndExit()
        }

        withExtendedLifetime(sources) {
            dispatchMain()
        }
    }
}
