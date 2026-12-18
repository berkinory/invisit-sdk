# @invisitdev/react-native

[invisit](https://invisit.dev) for React Native and Expo apps: screens, events, users, sessions, installs, updates and crashes. Events wait on the device while it is offline and go out in batches. It runs in Expo Go, needs no native code of its own, and never tracks across apps.

## Install

```sh
npx expo install @invisitdev/react-native @react-native-async-storage/async-storage expo-application expo-device expo-localization
```

Without Expo, use `react-native-device-info` instead of the three `expo-` packages. AsyncStorage keeps the queue and ids across launches; without it they last until the app closes.

With `@react-native-community/netinfo` installed, events held back while offline are sent as soon as the connection returns; without it they wait for the next retry, at most five minutes.

## Start

```tsx
import { InvisitProvider } from '@invisitdev/react-native'

export default function App() {
  return (
    <InvisitProvider appKey="invisit_pk_…" debug={__DEV__}>
      <Root />
    </InvisitProvider>
  )
}
```

Or, outside React, as early as the app starts:

```ts
import { Invisit } from '@invisitdev/react-native'

Invisit.init({ key: 'invisit_pk_…', debug: __DEV__ })
```

The key is the app's publishable key, from its settings in invisit. It is meant to ship inside the app.

`debug: true` marks a development build: the server checks every event and answers as usual, and stores nothing, so testing never shows up in your numbers.

## Screens

With Expo Router, once in the root layout:

```tsx
import { useInvisitScreens } from '@invisitdev/react-native/expo-router'

export default function RootLayout() {
  useInvisitScreens()
  return <Stack />
}
```

Screens are named by route, `/notes/[id]`, so every note counts as one screen.

With React Navigation:

```tsx
import { trackReactNavigation } from '@invisitdev/react-native'

const navigation = useNavigationContainerRef()
<NavigationContainer ref={navigation} onReady={() => trackReactNavigation(navigation)}>
```

Or by hand: `Invisit.screen('Settings')`.

## Events and users

```ts
Invisit.track('note_created', { words: 120 })

// At sign-in, with properties to keep on the user.
Invisit.identify(user.id, { set: { plan: 'pro' }, setOnce: { signup_method: 'apple' } })

// Sent with every screen and event from now on.
Invisit.register({ theme: 'dark' })

// At sign-out.
Invisit.reset()
```

Property values are strings, numbers, booleans or null; up to 32 per event. Anything else is left out with a warning when `debug` is on.

## Options

| Option       | Default                   | What it does                                                                                                                                                                                                           |
| ------------ | ------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `key`        | required                  | The app's publishable key (`appKey` on `InvisitProvider`).                                                                                                                                                             |
| `debug`      | `false`                   | A development build: checked, answered, never stored.                                                                                                                                                                  |
| `identity`   | `'install'`               | `'session'` mints a new id every session, so no two sessions can be tied together.                                                                                                                                     |
| `consent`    | `true`                    | `false` collects nothing until `Invisit.setConsent(true)`. `'pending'` keeps events in memory only, writing nothing to the device, until `setConsent` sends or discards them. `setConsent(false)` forgets the install. |
| `lifecycle`  | `true`                    | Opens, backgrounding, installs and updates.                                                                                                                                                                            |
| `crashes`    | `true`                    | Uncaught JavaScript errors, as crashes.                                                                                                                                                                                |
| `appVersion` | from the app              | The version, when neither expo-application nor react-native-device-info can tell it, as in Expo Go.                                                                                                                    |
| `storage`    | AsyncStorage              | Any `getItem`/`setItem`/`removeItem` store, MMKV for example.                                                                                                                                                          |
| `host`       | `https://api.invisit.dev` | Where the collector is.                                                                                                                                                                                                |
| `logLevel`   | `'warn'` in debug         | `'none'`, `'warn'`, or `'debug'` to also log every captured event and every send.                                                                                                                                      |

## Privacy

invisit never tracks across apps and never reads the advertising id. Add the config plugin so the iOS privacy manifest says what is collected:

```json
{ "expo": { "plugins": ["@invisitdev/react-native"] } }
```

## Moving from Phase

Replace `phase-analytics` with this package. On first launch the SDK takes over the Phase device id as the install id, so the history imported from Phase and what is sent from now on stay on one install.

An install id lives 13 months from its creation and is never extended; then a new one is minted. A Phase id counts from when Phase created it.

## License

MIT
