# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Teatime is a macOS 26+ menu bar app (Swift 6.2, SwiftPM, no Xcode project, no dependencies) that keeps the Mac awake. Light mode runs `caffeinate`. Strong mode also runs `pmset disablesleep`, so the Mac stays awake with the lid closed.

## Commands

```sh
swift test                                                            # all tests
swift test --filter AwakeControllerTests                              # one suite
swift test --filter 'AwakeControllerTests/lightOnlyUsesCaffeinate'    # one test
./build.sh                                                            # build/Teatime.app (release, universal, ad-hoc signed)
./build.sh icon                                                       # redraw Resources/AppIcon.icns, then build
swift run teatime-art screens <folder>                                # render the panel in every state to PNGs
swift format -i -r Sources Tests Package.swift                        # format the code, rules in .swift-format
./release.sh                                                          # notarize and publish; never run it unasked
```

- `SIGN_IDENTITY` overrides the ad-hoc signature.
- On GitHub, `ci.yml` runs the tests on every pull request, with the oldest macOS and Xcode that Teatime supports. `release.yml` runs `release.sh`; never start it unasked. Its header lists the secrets it needs.
- The user releases with `/release`. `release.sh` publishes the section of the version in `CHANGELOG.md` as the release notes. Changes outside a release don't touch that file.
- The Homebrew cask lives in the `OKatrych/homebrew-tap` repo. `release.sh` updates its version and checksum. Its `uninstall` and `zap` depend on the bundle ID and `LidSwitch.rulePath`.
- To run the app, open the built bundle, not `swift run Teatime`: notifications, the login item and the `teatime://` scheme need it.
- To check a UI change, run `teatime-art screens` and look at the PNGs. It uses the fakes, so it touches no system settings.

## Vocabulary

`Brew` is the mode (`light` or `strong`), `Steep` is the duration, and `Session` is one running period of staying awake. The names Light and Strong exist only in the code and in `teatime://` links. The panel has a switch instead, "Also with the lid closed".

## Architecture

`AwakeController` owns the only session and every rule for starting and ending it. UI, URL commands, power events and display events all call into it; none of them changes a session directly. `AppDelegate` is the composition root: it creates the real system objects and forwards macOS notifications to the controller.

The controller reaches macOS only through the protocols `SleepBlocking`, `LidSwitching` and `LidGuarding`, defined next to their implementations in `System/`. `TeatimeFakes` implements the same protocols for the tests and `teatime-art`, so a protocol change must reach the fakes too. Tests inject the clock and a throwaway `UserDefaults` suite.

Safety rules live in two places: `AwakeController.begin` refuses to start a session, and `SafetyPolicy` ends a running one.

### Lid sleep must always be restored

`pmset disablesleep` is saved to disk and outlives the app, so a bug here can leave a closed Mac running in a bag. Keep these properties:

- `holdLid()` sets `preferences.ownsLidSleep` and arms `LidGuard` *before* it changes the setting. They are cleared only once sleep is confirmed restored, or if sudo refused and nothing changed.
- `LidGuard` is a second copy of the app binary, started with `--lid-guard` and handled at the top of `Sources/Teatime/main.swift`. It waits on a pipe: end of file without a byte means Teatime died, and the guard restores sleep.
- If both processes die, `ownsLidSleep` is still set at the next launch and `recoverFromCrash()` restores sleep.
- `LidSwitch` trusts the kernel's `SleepDisabled` flag, not the exit status of `pmset`. `refresh()` compares that flag with what the controller believes.
- The sudoers rule allows two exact commands without wildcards. `LidSwitch.rule` and `LidSwitch.pmsetArguments` must stay in step; `SystemTests` checks this.

### Other behavior to preserve

- `AdministratorTask` shows the administrator prompt from a second copy of the app binary, handled in `main.swift` like the lid guard. It takes only fixed task names, never a script. Don't replace it with `osascript`: macOS then warns about an unverified script. The prompt is free of that warning only in a notarized build.
- A failed `begin` leaves a session that is already running as it was. `Caffeinate.start` launches the new process before it ends the old one, so there is no gap.
- Automatic starts (when an external display connects) are always Light.
- The main page has one fixed height, and its sections are pinned instead of stacked, so the switches never move. After a change of section it ignores clicks for a moment: "Start" and "Let It Sleep" are in the same place, and a double-click would undo itself.
- `StopReason.explanation` decides whether the user hears about a stop. Nil means no notification and no `lastStop`.

## Conventions

- Texts in the UI are easy to understand and have one meaning. The explanation under a switch stays the same whether it is on or off.
- Every target defaults to `MainActor` isolation. Plain model types are marked `nonisolated`, and callbacks that arrive on the main queue use `MainActor.assumeIsolated`.
- Symbols shared between targets are `package`, not `public`.
- A new setting in `Preferences` needs a property with a `didSet` that saves it and a line in `init` that loads it. Defaults other than false or zero go in `register(defaults:)`.
- `SystemTests` runs the real `caffeinate`, `visudo` and lid guard process. Nothing in the tests runs `pmset` or `sudo`, and it should stay that way.
- `PanelTests` clicks through the real icon and panel, so `swift test` needs a logged-in desktop and shows the panel for a few seconds. It finds controls by accessibility label. Never read the event queue there (`NSApp.nextEvent`, `performClick`): that ends the test process early.
