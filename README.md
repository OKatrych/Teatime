# Teatime

Teatime keeps your Mac awake from the menu bar. Click a time and it starts. One switch decides what happens when you close the lid:

| Also with the lid closed | Off | On |
|---|---|---|
| Stays awake when idle | Yes | Yes |
| Stays awake with the lid closed | No | Yes, on battery and without a display |
| How | `caffeinate` | `caffeinate` and `pmset disablesleep` |
| Needs an administrator | No | Once |

<p>
  <img src="docs/running.png" width="240" alt="A two-hour session">
  <img src="docs/lid-closed.png" width="240" alt="A session that goes on with the lid closed, with a lid on the cup">
  <img src="docs/settings.png" width="240" alt="Settings">
</p>

The cup shows the time left. In the menu bar, an empty cup means off, a cup with steam means on, and a cup with a lid means on with the lid closed too.

## Install

You need macOS 26 or later.

```sh
brew install --cask okatrych/tap/teatime
```

Or download the zip from [Releases](https://github.com/OKatrych/Teatime/releases/latest) and move Teatime to your Applications folder. To build it yourself, see [Development](#development).

Click the cup to open the panel. Right-click it to start or stop right away. You can swap the two in Settings.

## How it works with the lid closed

Closing the lid puts a Mac to sleep whatever `caffeinate` says. Only `pmset disablesleep` prevents that, and it needs root. The first time you turn on **Also with the lid closed**, Teatime asks for an administrator password and adds `/etc/sudoers.d/teatime`. That rule lets your account run two exact commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

To remove the rule, open Settings and choose **Remove…**, or run `sudo rm /etc/sudoers.d/teatime`. `brew uninstall --zap teatime` removes it together with the app and its settings.

macOS saves this setting to disk and it outlives the app that set it, so Teatime makes sure it gets undone:

- **Stopping or quitting** restores sleep.
- **A crash or force quit** is caught by a small guard process, which restores sleep.
- **If both are killed or the power fails**, the next launch restores sleep.
- **If another app turned sleep off**, the panel says so and offers to turn it back on.

Teatime also stops at the battery limit (20% by default), when Low Power Mode turns on while on battery, and, with the lid switch on, when macOS reports a critical temperature. When you close the lid with no other display connected, Teatime turns the screen off.

A closed Mac under heavy load gets hot. Don't put it in a bag while Teatime keeps it awake.

## Automation

```sh
open -g "teatime:///activate"
open -g "teatime:///activate?minutes=30"
open -g "teatime:///activate?hours=2&mode=strong"
open -g "teatime:///deactivate"
open -g "teatime:///toggle"
```

Durations can be `seconds`, `minutes` or `hours`. `mode=strong` also works with the lid closed, `mode=light` does not. Without a duration or mode, Teatime uses the last duration you clicked in the panel and the lid switch.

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
