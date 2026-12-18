# invisit for Swift

## 0.1.0 (2026-12-18)

### Added

- The first release: screens, events, users and their properties, sessions, installs, updates, abnormal exits and crashes from iOS apps, queued on the device while offline and sent in batches.
- `.invisitScreen(_:)` records screens from SwiftUI.
- Crashes come from MetricKit on the next launch, with no signal handler.
- Apps moving from the Phase SDK keep their installs: the Phase device id becomes the install id on first launch.
- A privacy manifest declares what invisit collects.
- `consent: .pending` holds a launch's calls in memory, writing nothing, until the app's consent prompt is answered.
