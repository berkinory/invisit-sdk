# invisit for Swift

## 0.1.1 (2026-12-26)

### Fixed

- With `consent: .pending`, the launch keeps its own time when consent is granted, so the first visit is one session instead of two.
- A very long `Retry-After` from a server or proxy no longer crashes the app. The wait is capped at 71 hours, the age at which queued events are dropped.

## 0.1.0 (2026-12-18)

### Added

- The first release: screens, events, users and their properties, sessions, installs, updates, abnormal exits and crashes from iOS apps, queued on the device while offline and sent in batches.
- `.invisitScreen(_:)` records screens from SwiftUI.
- Crashes come from MetricKit on the next launch, with no signal handler.
- Apps moving from the Phase SDK keep their installs: the Phase device id becomes the install id on first launch.
- A privacy manifest declares what invisit collects.
- `consent: .pending` holds a launch's calls in memory, writing nothing, until the app's consent prompt is answered.
