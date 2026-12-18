# @invisitdev/react-native

## 0.1.0 (2026-12-18)

### Added

- The first release: screens, events, users and their properties, sessions, installs, updates and crashes from React Native and Expo apps, queued on the device while offline and sent in batches.
- `useInvisitScreens` for Expo Router and `trackReactNavigation` for React Navigation record screens by route.
- Apps moving from the Phase SDK keep their installs: the Phase device id becomes the install id on first launch.
- The Expo config plugin declares what invisit collects in the app's iOS privacy manifest.
- With `@react-native-community/netinfo` installed, events held back while offline go as soon as the connection returns.
