# @invisitdev/react-native

## 0.1.1 (2026-12-26)

### Fixed

- `setConsent(false)` called while the app is still starting is applied and remembered. It used to be lost, and that launch's events were sent.
- A user who refused stays refused when collection is turned off and on again in the app's settings, or an SDK update lifts a retirement.
- Granting consent after a start without it records the launch, and the install when it is new. Both were missing, so apps that start with `consent: false` counted too few installs.
- Counts of dropped events no longer go below zero when the queue is cleared while a batch is on its way.

## 0.1.0 (2026-12-18)

### Added

- The first release: screens, events, users and their properties, sessions, installs, updates and crashes from React Native and Expo apps, queued on the device while offline and sent in batches.
- `useInvisitScreens` for Expo Router and `trackReactNavigation` for React Navigation record screens by route.
- Apps moving from the Phase SDK keep their installs: the Phase device id becomes the install id on first launch.
- The Expo config plugin declares what invisit collects in the app's iOS privacy manifest.
- With `@react-native-community/netinfo` installed, events held back while offline go as soon as the connection returns.
