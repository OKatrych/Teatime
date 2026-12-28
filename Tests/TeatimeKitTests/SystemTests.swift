import Foundation
import Testing
@testable import TeatimeKit

@Suite struct SystemTests {
    @Test(arguments: [
        ("teatime:///activate", URLCommand.activate(nil, nil)),
        ("teatime://activate?minutes=5", .activate(.minutes(5), nil)),
        ("teatime:///activate?hours=1.5&mode=strong", .activate(.seconds(5400), .strong)),
        ("teatime:///activate?seconds=30&mode=light", .activate(.seconds(30), .light)),
        ("teatime:///deactivate", .deactivate),
        ("TEATIME://toggle", .toggle),
    ])
    func parsesURLs(text: String, expected: URLCommand) {
        #expect(URLCommand(URL(string: text)!) == expected)
    }

    @Test(arguments: [
        "teatime:///activate?minutes=-5", "teatime:///activate?minutes=soon", "teatime:///activate?minutes=inf",
        "teatime:///activate?minutes=nan", "teatime:///activate?hours=1e300", "teatime:///activate?mode=espresso",
        "teatime:///explode", "https:///toggle",
    ])
    func rejectsBadURLs(text: String) {
        #expect(URLCommand(URL(string: text)!) == nil)
    }

    @Test func caffeinateArguments() {
        #expect(Caffeinate.arguments(keepsDisplayOn: true, seconds: nil, owner: 7) == ["-di", "-w", "7"])
        #expect(Caffeinate.arguments(keepsDisplayOn: false, seconds: 90, owner: 7) == ["-i", "-t", "90", "-w", "7"])
    }

    /// Runs the real tool, because a typo in the arguments would otherwise go unnoticed.
    @Test func caffeinateReallyBlocksSleepAndExits() async throws {
        let caffeinate = Caffeinate()
        var exits = 0
        caffeinate.onExit = { exits += 1 }
        try caffeinate.start(keepsDisplayOn: false, until: nil)
        try caffeinate.start(keepsDisplayOn: false, until: .now + 1)
        try await Task.sleep(for: .seconds(2.5))
        #expect(exits == 1)
        try caffeinate.start(keepsDisplayOn: false, until: nil)
        caffeinate.stop()
        try await Task.sleep(for: .seconds(0.3))
        #expect(exits == 1)
    }

    /// Runs the real guard process. It ends with "all clear", because without that it runs pmset.
    @Test func lidGuardOutlivesKillallAndObeysAllClear() async throws {
        final class Anchor {}
        let guardProcess = Process()
        guardProcess.executableURL = Bundle(for: Anchor.self).bundleURL.deletingLastPathComponent().appending(path: "Teatime")
        guardProcess.arguments = [LidGuard.argument]
        let pipe = Pipe()
        guardProcess.standardInput = pipe
        try guardProcess.run()
        try await Task.sleep(for: .seconds(0.5))
        guardProcess.terminate()
        try await Task.sleep(for: .seconds(0.3))
        #expect(guardProcess.isRunning)
        try pipe.fileHandleForWriting.write(contentsOf: Data([1]))
        try await Task.sleep(for: .seconds(0.5))
        #expect(!guardProcess.isRunning)
        if !guardProcess.isRunning { #expect(guardProcess.terminationStatus == 0) }
    }

    @Test func sudoersRuleIsValidAndExact() throws {
        let rule = LidSwitch.rule(uid: 501)
        let file = FileManager.default.temporaryDirectory.appending(path: "teatime-\(UUID().uuidString)")
        try (rule + "\n").write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let check = try Command.run("/usr/sbin/visudo", ["-cf", file.path])
        #expect(check.status == 0, "\(check.error)")
        #expect(!rule.contains("*"))
        // The rule must permit exactly what the app runs.
        for disabled in [true, false] {
            #expect(rule.contains(LidSwitch.pmsetArguments(disabled: disabled).dropFirst().joined(separator: " ")))
        }
    }

    @Test func installScriptParses() throws {
        let check = try Command.run("/bin/sh", ["-n", "-c", LidSwitch.installScript(uid: 501)])
        #expect(check.status == 0, "\(check.error)")
    }
}
