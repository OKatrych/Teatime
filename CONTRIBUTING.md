# Contributing

You need Xcode 26 or later. Teatime is a Swift package without dependencies, so there is no Xcode project. To work in Xcode, open the folder itself.

```sh
swift test                                       # run the tests
swift format -i -r Sources Tests Package.swift   # format the code
./build.sh                                       # build build/Teatime.app
./build.sh icon                                  # redraw the app icon, then build
swift run teatime-art screens <folder>           # draw the panel in every state, to look at a UI change
```

The tests click through the real panel, so it appears on your screen for a few seconds. They never change the sleep settings of your Mac. GitHub runs the same tests on every pull request.

To try the app, open `build/Teatime.app`. Notifications, "Open at login" and `teatime://` links don't work with `swift run Teatime`.

`Sources/TeatimeKit/AwakeController.swift` contains every rule for starting and ending a session. The files in `System` talk to macOS, and the files in `UI` draw the panel.
