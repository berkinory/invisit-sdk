import { useState, type ReactNode } from 'react'
import { version } from '../package.json'
import { InvisitClient } from './core/client.ts'
import type { InvisitOptions } from './core/types.ts'
import { reactNativeRuntime } from './platform.ts'

/** The SDK. Call `Invisit.init` once, as early as the app starts, or render `InvisitProvider`. */
export const Invisit: InvisitClient = new InvisitClient(reactNativeRuntime(), version)

/* `key` is React's own prop and never reaches a component, so the provider takes `appKey`. */
export interface InvisitProviderProps extends Omit<InvisitOptions, 'key'> {
  /** The app's publishable key, `invisit_pk_…`. */
  readonly appKey: string
  readonly children?: ReactNode
}

/** Starts invisit when the app first renders. */
export function InvisitProvider({ children, appKey, ...options }: InvisitProviderProps): ReactNode {
  useState(() => Invisit.init({ ...options, key: appKey }))
  return children
}

interface NavigationRef {
  addListener(event: 'state', callback: () => void): () => void
  getCurrentRoute(): { readonly name: string } | undefined
  isReady(): boolean
}

/**
 * Records a screen view whenever React Navigation lands on another route, named by the route.
 * Call it from the container's `onReady`; it returns a function that stops it.
 *
 * @example
 * const navigation = useNavigationContainerRef()
 * <NavigationContainer ref={navigation} onReady={() => trackReactNavigation(navigation)}>
 */
export function trackReactNavigation(navigation: NavigationRef): () => void {
  let last: string | undefined
  const record = () => {
    const name = navigation.isReady() ? navigation.getCurrentRoute()?.name : undefined
    if (name === undefined || name === last) return
    last = name
    Invisit.screen(name)
  }
  record()
  return navigation.addListener('state', record)
}

export type { IdentifyTraits, InvisitClient } from './core/client.ts'
export type { InvisitOptions, KeyValueStorage, LogLevel } from './core/types.ts'
