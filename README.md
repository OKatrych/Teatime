# Teatime

Teatime keeps your Mac awake from the menu bar. It has two strengths:

| | Light | Strong |
|---|---|---|
| Stays awake when idle | Yes | Yes |
| Stays awake with the lid closed | No | Yes, on battery and without a display |
| How | `caffeinate` | `caffeinate` and `pmset disablesleep` |
| Needs an administrator | No | Once |

<p>
  <img src="docs/light.png" width="240" alt="Light mode with a two-hour timer">
  <img src="docs/strong.png" width="240" alt="Strong mode, with a lid on the cup">
  <img src="docs/settings.png" width="240" alt="Settings">
</p>

The cup shows the time left. In the menu bar, an empty cup means off, a cup with steam means Light, and a cup with a lid means Strong.

## Install

You need macOS 26 or later.

```sh
brew install --cask okatrych/tap/teatime
```

Or download the zip from [Releases](https://github.com/OKatrych/Teatime/releases/latest) and move Teatime to your Applications folder. To build it yourself, see [Development](#development).

Click the cup to open the panel. Right-click it to start or stop right away. You can swap the two in Settings.

## How Strong works

Closing the lid puts a Mac to sleep whatever `caffeinate` says. Only `pmset disablesleep` prevents that, and it needs root. The first time you pick Strong, Teatime asks for an administrator password and adds `/etc/sudoers.d/teatime`. That rule lets your account run two exact commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

To remove the rule, choose **Settings > Remove…**, or run `sudo rm /etc/sudoers.d/teatime`. `brew uninstall --zap teatime` removes it together with the app and its settings.

macOS saves this setting to disk and it outlives the app that set it, so Teatime makes sure it gets undone:

- **Stopping or quitting** restores sleep.
- **A crash or force quit** is caught by a small guard process, which restores sleep.
- **If both are killed or the power fails**, the next launch restores sleep.
- **If another app turned sleep off**, the panel says so and offers to turn it back on.

Strong also stops at the battery limit (20% by default), and when macOS reports a critical temperature. When you close the lid with no other display connected, Teatime turns the screen off.

A closed Mac under heavy load gets hot. Don't put it in a bag while Strong is on.

## Automation

```sh
open -g "teatime:///activate"
open -g "teatime:///activate?minutes=30"
open -g "teatime:///activate?hours=2&mode=strong"
open -g "teatime:///deactivate"
open -g "teatime:///toggle"
```

Durations can be `seconds`, `minutes` or `hours`. Without a duration or mode, Teatime uses what is selected in the panel.

## Development

You need Xcode 26 or later.

```sh
swift test
./build.sh                               # build/Teatime.app
./build.sh icon                          # redraw the app icon, then build
swift run teatime-art screens <folder>   # render the panel in every state
./release.sh                             # publish the version in Resources/Info.plist
```

`Sources/TeatimeKit/AwakeController.swift` owns the session and every rule for starting and ending it. The files in `System` talk to macOS.

## Credits

Inspired by [KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) and [Sleepless](https://github.com/Aboudjem/Sleepless). Teatime shares no code with either.

## License

[MIT](LICENSE)
