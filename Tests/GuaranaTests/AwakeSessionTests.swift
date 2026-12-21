import Foundation
import Testing
@testable import Guarana

/// These run the real `/usr/bin/caffeinate`. Lid-closed awake stays off throughout, so the
/// tests never touch the system's lid sleep setting.
@MainActor
@Suite(.serialized) struct AwakeSessionTests {
    /// A clock the test advances by hand.
    @MainActor
    private final class FakeClock {
        var now: TimeInterval = 1_000
    }

    @MainActor
    private final class Recorder {
        var sessions: [TimeInterval] = []
        var changes = 0
    }

    private func makeSession(
        options: AwakeSession.Options = AwakeSession.Options()
    ) -> (AwakeSession, FakeClock, Recorder) {
        let clock = FakeClock()
        let recorder = Recorder()
        let session = AwakeSession(options: options) { clock.now }
        session.onEnd = { recorder.sessions.append($0) }
        session.onChange = { recorder.changes += 1 }
        return (session, clock, recorder)
    }

    private func isAlive(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0
    }

    private func arguments(of pid: pid_t) throws -> String {
        let ps = Process()
        let pipe = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "args=", "-p", String(pid)]
        ps.standardOutput = pipe
        try ps.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func caffeinateArguments() {
        #expect(AwakeSession.caffeinateArguments(keepDisplayOn: true, watching: "42") == ["-i", "-d", "-w", "42"])
        #expect(AwakeSession.caffeinateArguments(keepDisplayOn: false, watching: "42") == ["-i", "-w", "42"])
    }

    @Test func startAndStopRecordOneSession() throws {
        let (session, clock, recorder) = makeSession()
        #expect(!session.isActive)
        #expect(session.duration == nil)

        try session.start()
        let pid = try #require(session.caffeinatePID)
        #expect(session.isActive)
        #expect(isAlive(pid))
        #expect(!session.isLidSleepDisabled)

        clock.now += 90
        #expect(session.duration == 90)

        session.stop()
        #expect(!session.isActive)
        #expect(!isAlive(pid))
        #expect(recorder.sessions == [90])

        // Stopping again, as quitting after a signal does, must not count a second session.
        session.stop()
        #expect(recorder.sessions == [90])
        #expect(recorder.changes == 2)
    }

    @Test func startingTwiceKeepsOneCaffeinate() throws {
        let (session, _, _) = makeSession()
        try session.start()
        let pid = try #require(session.caffeinatePID)

        try session.start()
        #expect(session.caffeinatePID == pid)

        session.stop()
    }

    @Test func toggleSwitchesBetweenStates() throws {
        let (session, _, recorder) = makeSession()

        try session.toggle()
        #expect(session.isActive)
        try session.toggle()
        #expect(!session.isActive)
        #expect(recorder.sessions.count == 1)
    }

    @Test func changingDisplayOptionRestartsCaffeinateWithinTheSameSession() throws {
        let (session, clock, recorder) = makeSession()
        try session.start()
        let first = try #require(session.caffeinatePID)
        #expect(try arguments(of: first).contains("-d"))

        clock.now += 30
        try session.setKeepDisplayOn(false)
        let second = try #require(session.caffeinatePID)

        #expect(second != first)
        #expect(!isAlive(first))
        #expect(!(try arguments(of: second).contains("-d")))
        #expect(session.options.keepDisplayOn == false)
        // The restart is internal: no session ended and the clock kept running.
        #expect(recorder.sessions.isEmpty)
        clock.now += 30
        #expect(session.duration == 60)

        session.stop()
        #expect(recorder.sessions == [60])
    }

    @Test func optionsCanChangeWhileOff() throws {
        let (session, _, recorder) = makeSession()

        try session.setKeepDisplayOn(false)
        try session.setStayAwakeWithLidClosed(true)

        #expect(session.options == AwakeSession.Options(keepDisplayOn: false, stayAwakeWithLidClosed: true))
        #expect(!session.isActive)
        #expect(!session.isLidSleepDisabled)
        #expect(recorder.changes == 2)
    }

    @Test func sessionEndsWhenCaffeinateDies() async throws {
        let (session, clock, recorder) = makeSession()
        try session.start()
        let pid = try #require(session.caffeinatePID)

        clock.now += 12
        kill(pid, SIGKILL)
        try await waitUntil { !session.isActive }

        #expect(!session.isActive)
        #expect(recorder.sessions == [12])
    }

    @Test func staleExitOfAReplacedCaffeinateIsIgnored() async throws {
        let (session, _, recorder) = makeSession()
        try session.start()

        try session.setKeepDisplayOn(false)
        // Give any exit notification from the replaced caffeinate time to arrive.
        try await Task.sleep(for: .milliseconds(200))

        #expect(session.isActive)
        #expect(recorder.sessions.isEmpty)
        session.stop()
    }
}
