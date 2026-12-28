# Teatime

Teatime is a small menu bar app that keeps your Mac awake. Click a time and it starts. When the time is over, your Mac can sleep again. With one more switch, your Mac also stays awake when you close the lid, on battery and without an external display.

<p>
  <img src="docs/running.png" width="240" alt="A two-hour session">
  <img src="docs/lid-closed.png" width="240" alt="A session that goes on with the lid closed, with a lid on the cup">
  <img src="docs/settings.png" width="240" alt="Settings">
</p>

## Install

You need macOS 26 or later.

```sh
brew install --cask okatrych/tap/teatime
```

If you don't use Homebrew, download the zip from [Releases](https://github.com/OKatrych/Teatime/releases/latest), unpack it, and move Teatime to your Applications folder.

## Use

1. Click the cup in the menu bar.
2. Click a time, or "No limit".
3. If you want to stop early, click "Let It Sleep".

The cup in the panel shows the time left. In the menu bar, an empty cup means off, a cup with steam means on, and a cup with a lid means on with the lid closed too.

You can also right-click the cup in the menu bar to start or stop right away. To swap the two clicks, change the battery limit or open Teatime at login, click the three dots in the panel and choose "Settings…".

## Does it work with the lid closed?

Yes, if you turn on "Also with the lid closed":

| Also with the lid closed | Off | On |
|---|---|---|
| Stays awake when idle | Yes | Yes |
| Stays awake with the lid closed | No | Yes, on battery and without a display |
| How | `caffeinate` | `caffeinate` and `pmset disablesleep` |
| Needs an administrator | No | Once |

When you close the lid and no other display is connected, Teatime turns the screen off.

> [!WARNING]
> Do not put a closed Mac in a bag while Teatime keeps it awake. A closed Mac under heavy load gets hot.

## Why does it ask for an administrator password?

A Mac sleeps when you close the lid, and `caffeinate` can't prevent that. Only `pmset disablesleep` can, but it needs administrator rights. So the first time you turn on the switch, macOS asks for an administrator password, and Teatime adds the file `/etc/sudoers.d/teatime`. The rule in this file lets your account run two exact commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

To remove the rule, open Settings and click "Remove…".

## What happens if Teatime crashes?

Your Mac can still sleep again. macOS saves `disablesleep` to disk, where it outlives the app that set it, so Teatime always undoes it:

- If you stop or quit Teatime, it restores sleep.
- If Teatime crashes or you force quit it, a small guard process restores sleep.
- If the guard process is killed too, or the power fails, Teatime restores sleep the next time it opens.

If another app turned sleep off, the panel tells you and offers to turn it on again.

## When does it stop by itself?

Teatime stops when the time is over, and also in these cases:

- The battery reaches the limit, which is 20% until you change it.
- Low Power Mode turns on while your Mac runs on battery.
- macOS reports a critical temperature while "Also with the lid closed" is on.

The panel then shows the reason.

## Uninstall

```sh
brew uninstall --zap teatime
```

This removes the app, its settings and the administrator rule. If you installed Teatime without Homebrew, first click "Remove…" in Settings, and then move the app to the Trash. If the app is already gone, `sudo rm /etc/sudoers.d/teatime` removes the rule.

## Automation

Scripts and other apps can control Teatime with links:

```sh
open -g "teatime:///activate"
open -g "teatime:///activate?minutes=30"
open -g "teatime:///activate?hours=2&mode=strong"
open -g "teatime:///deactivate"
open -g "teatime:///toggle"
```

A duration can be in `seconds`, `minutes` or `hours`. With `mode=strong`, your Mac also stays awake with the lid closed. With `mode=light`, it does not. If a link has no duration or mode, Teatime uses the last duration you clicked in the panel and the position of the lid switch.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to build and test Teatime.

## Credits

[KeepingYouAwake](https://github.com/newmarcel/KeepingYouAwake) and [Sleepless](https://github.com/Aboudjem/Sleepless) inspired Teatime. It shares no code with either.

## License

[MIT](LICENSE)
