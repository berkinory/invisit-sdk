import { AppState, Platform } from 'react-native'
import type { AppPlatform, DeviceFacts, KeyValueStorage, Runtime } from './core/types.ts'

interface ExpoApplication {
  nativeApplicationVersion?: string | null
  nativeBuildVersion?: string | null
  applicationId?: string | null
}
interface ExpoDevice {
  osVersion?: string | null
  modelId?: string | null
  modelName?: string | null
}
interface ExpoLocalization {
  getLocales?: () => { languageTag?: string }[]
  getCalendars?: () => { timeZone?: string | null }[]
}
interface DeviceInfo {
  getVersion?: () => string
  getBuildNumber?: () => string
  getBundleId?: () => string
  getSystemVersion?: () => string
  getDeviceId?: () => string
  getModel?: () => string
}
interface NetInfo {
  addEventListener(listener: (state: { isConnected: boolean | null }) => void): () => void
}
interface AsyncStorage {
  getItem(key: string): Promise<string | null>
  setItem(key: string, value: string): Promise<void>
  removeItem(key: string): Promise<void>
}

/* Optional peers, read when installed. Metro bundles a require written inside a try as an optional
   dependency, so each stays literally in its own try. */
let expoApplication: ExpoApplication | null = null
let expoDevice: ExpoDevice | null = null
let expoLocalization: ExpoLocalization | null = null
let deviceInfo: DeviceInfo | null = null
let asyncStorage: AsyncStorage | null = null
let netInfo: NetInfo | null = null
try {
  expoApplication = require('expo-application') as ExpoApplication
} catch {}
try {
  expoDevice = require('expo-device') as ExpoDevice
} catch {}
try {
  expoLocalization = require('expo-localization') as ExpoLocalization
} catch {}
try {
  deviceInfo = (require('react-native-device-info') as { default?: DeviceInfo }).default ?? null
} catch {}
try {
  asyncStorage =
    (require('@react-native-async-storage/async-storage') as { default?: AsyncStorage }).default ??
    null
} catch {}
try {
  netInfo = (require('@react-native-community/netinfo') as { default?: NetInfo }).default ?? null
} catch {}

const text = (value: unknown): string | undefined =>
  typeof value === 'string' && value !== '' ? value : undefined

function call(fn: (() => string) | undefined): string | undefined {
  try {
    return text(fn?.())
  } catch {
    return undefined
  }
}

function platform(): AppPlatform {
  const os = Platform.OS as string
  if (os === 'ios') {
    if (Platform.isTV) return 'tvos'
    return (Platform as { isPad?: boolean }).isPad ? 'ipados' : 'ios'
  }
  if (os === 'android' || os === 'macos' || os === 'windows' || os === 'web' || os === 'visionos') {
    return os
  }
  return 'ios'
}

/* The model as the platform names it: an iPhone by its identifier (iPhone17,1), which also tells
   the variant apart, an Android phone by its model name. */
function model(): string | undefined {
  if (Platform.OS === 'ios') {
    return text(expoDevice?.modelId) ?? call(deviceInfo?.getDeviceId)
  }
  return text(expoDevice?.modelName) ?? call(deviceInfo?.getModel)
}

function locale(): string | undefined {
  try {
    const tag = expoLocalization?.getLocales?.()[0]?.languageTag
    if (tag) return tag
    return text(Intl.DateTimeFormat().resolvedOptions().locale)
  } catch {
    return undefined
  }
}

function timezone(): string | undefined {
  try {
    return (
      text(expoLocalization?.getCalendars?.()[0]?.timeZone) ??
      text(Intl.DateTimeFormat().resolvedOptions().timeZone)
    )
  } catch {
    return undefined
  }
}

function device(): DeviceFacts {
  const facts: { -readonly [K in keyof DeviceFacts]: DeviceFacts[K] } = { platform: platform() }
  const osVersion =
    text(expoDevice?.osVersion) ??
    call(deviceInfo?.getSystemVersion) ??
    // On Android, Platform.Version is the API level, not the release.
    (Platform.OS === 'ios' ? text(String(Platform.Version)) : undefined)
  const bundleId = text(expoApplication?.applicationId) ?? call(deviceInfo?.getBundleId)
  // Inside Expo Go these describe Expo Go itself, not the app it runs.
  const expoGo = bundleId?.toLowerCase() === 'host.exp.exponent'
  const appVersion = expoGo
    ? undefined
    : (text(expoApplication?.nativeApplicationVersion) ?? call(deviceInfo?.getVersion))
  const appBuild = expoGo
    ? undefined
    : (text(expoApplication?.nativeBuildVersion) ?? call(deviceInfo?.getBuildNumber))
  const values = {
    osVersion,
    model: model(),
    locale: locale(),
    timezone: timezone(),
    appVersion,
    appBuild,
    bundleId: expoGo ? undefined : bundleId,
  }
  for (const [key, value] of Object.entries(values)) {
    if (value !== undefined) (facts as Record<string, string>)[key] = value
  }
  return facts
}

/* Without AsyncStorage the queue and ids live only as long as the process. */
function memoryStorage(): KeyValueStorage {
  const values = new Map<string, string>()
  let warned = false
  return {
    getItem: async (key) => values.get(key) ?? null,
    setItem: async (key, value) => {
      if (!warned) {
        warned = true
        console.warn(
          '[invisit] @react-native-async-storage/async-storage is not installed: events and ids are kept only until the app closes.',
        )
      }
      values.set(key, value)
    },
    removeItem: async (key) => {
      values.delete(key)
    },
  }
}

interface ErrorUtilsLike {
  getGlobalHandler(): (error: unknown, isFatal?: boolean) => void
  setGlobalHandler(handler: (error: unknown, isFatal?: boolean) => void): void
}

export function reactNativeRuntime(): Runtime {
  return {
    storage: asyncStorage ?? memoryStorage(),
    fetch: (url, init) => fetch(url, init),
    now: () => Date.now(),
    device,
    onAppState(listener) {
      const subscription = AppState.addEventListener('change', (state) => {
        // iOS passes through "inactive" for a moment (Control Center, a call): not a background.
        if (state === 'active' || state === 'background') listener(state)
      })
      return () => subscription.remove()
    },
    onUncaughtError(listener) {
      const errorUtils = (globalThis as { ErrorUtils?: ErrorUtilsLike }).ErrorUtils
      if (!errorUtils) return () => {}
      const previous = errorUtils.getGlobalHandler()
      errorUtils.setGlobalHandler((error, isFatal) => {
        try {
          listener(error, isFatal === true)
        } finally {
          previous(error, isFatal)
        }
      })
      return () => errorUtils.setGlobalHandler(previous)
    },
    ...(netInfo === null
      ? {}
      : {
          onReconnect(listener: () => void) {
            // The listener also hears the current state on subscribing: only a change counts.
            let connected: boolean | null = null
            return netInfo!.addEventListener((state) => {
              if (state.isConnected === true && connected === false) listener()
              connected = state.isConnected
            })
          },
        }),
    setTimer(callback, ms) {
      const timer = setTimeout(callback, ms)
      return () => clearTimeout(timer)
    },
  }
}
