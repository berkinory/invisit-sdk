# invisit for Swift

[invisit](https://invisit.dev) for iOS apps: screens, events, users, sessions, installs, updates and crashes. Events wait on the device while it is offline and go out in batches. Written in Swift 6 with strict concurrency, with no dependencies, and it never tracks across apps.

Requires iOS 15, iPadOS 15, macOS 12, tvOS 15 or visionOS 1, and Swift 6.

## Install

In Xcode, File → Add Package Dependencies, with `https://github.com/berkinory/invisit-sdk`. Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/berkinory/invisit-sdk", from: "0.1.0")
]
```

and `.product(name: "Invisit", package: "invisit-sdk")` in your target's dependencies.

## Start

As early as the app starts:

```swift
import Invisit

@main
struct NotesApp: App {
    init() {
        #if DEBUG
        Invisit.start(key: "invisit_pk_…", options: InvisitOptions(debug: true))
        #else
        Invisit.start(key: "invisit_pk_…")
        #endif
    }

    var body: some Scene {
        WindowGroup { RootView() }
    }
}
```

With UIKit, call it from `application(_:didFinishLaunchingWithOptions:)`.

The key is the app's publishable key, from its settings in invisit. It is meant to ship inside the app.

`debug: true` marks a development build: the server checks every event and answers as usual, and stores nothing, so testing never shows up in your numbers.

Every call returns at once, never throws, and is safe from any thread.

## Screens

With SwiftUI, on each screen's root view:

```swift
NoteList()
    .invisitScreen("Notes")
```

With UIKit, from `viewDidAppear(_:)`: `Invisit.screen("Settings")`.

## Events and users

```swift
Invisit.track("note_created", properties: ["words": 120])

// At sign-in, with properties to keep on the user.
Invisit.identify(user.id, set: ["plan": "pro"], setOnce: ["signup_method": "apple"])

// Sent with every screen and event from now on.
Invisit.register(["theme": "dark"])

// At sign-out.
Invisit.reset()
```

Property values are strings, numbers, booleans, dates or nil; up to 32 per event. Anything else is left out with a warning when `debug` is on.

## Options

| Option      | Default                   | What it does                                                                                                                                                                         |
| ----------- | ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `debug`     | `false`                   | A development build: checked, answered, never stored.                                                                                                                                |
| `identity`  | `.install`                | `.session` mints a new id every session, so no two sessions can be tied together.                                                                                                    |
| `consent`   | `.granted`                | `.denied` collects nothing until `Invisit.setConsent(true)`. `.pending` holds calls in memory, writing nothing, until `setConsent` answers. `setConsent(false)` forgets the install. |
| `lifecycle` | `true`                    | Opens, backgrounding, installs, updates and abnormal exits.                                                                                                                          |
| `crashes`   | `true`                    | Crashes, from the reports MetricKit delivers on the next launch.                                                                                                                     |
| `host`      | `https://api.invisit.dev` | Where the collector is.                                                                                                                                                              |
| `logLevel`  | `.warn` in debug          | `.none`, `.warn`, or `.debug` to also log every captured event and every send.                                                                                                       |

## Crashes

Crashes come from MetricKit, which reports them on the next launch. invisit installs no signal handler, so it works next to Crashlytics or Sentry. A run that ended in the foreground with no crash report, such as a watchdog kill or the system reclaiming memory, is recorded as an abnormal exit.

## Privacy

invisit never tracks across apps and never reads the advertising id, so it needs no App Tracking Transparency prompt. The package ships a privacy manifest declaring what it collects (device id, the user id an app passes to `identify`, product interaction, crash data and coarse location, for analytics, not tracking) and the one required-reason API it uses (UserDefaults, `CA92.1`, read once to take over a Phase install). Its files live in Application Support and are kept out of device backups.

## Moving from Phase

Replace the Phase package with this one. On first launch the SDK takes over the Phase device id as the install id and removes Phase's stored values, so the history imported from Phase and what is sent from now on stay on one install.

## License

MIT
