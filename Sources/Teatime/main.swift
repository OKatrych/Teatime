import AppKit
import TeatimeKit

if CommandLine.arguments.contains(LidGuard.argument) { LidGuard.runAndExit() }
if CommandLine.arguments.contains(AdministratorTask.argument) { AdministratorTask.runAndExit() }

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
