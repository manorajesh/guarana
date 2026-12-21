import AppKit

// AwakeSession re-runs this executable as "Guarana --lid-guard <pid>" to hold lid sleep
// off on its behalf. In that mode there is no UI: see LidSleep.runGuard.
let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == LidSleep.guardArgument, let parentPID = pid_t(arguments[2]) {
    LidSleep.runGuard(parentPID: parentPID)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
