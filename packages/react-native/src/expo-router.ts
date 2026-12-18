import { useEffect } from 'react'
import { Invisit } from './index.ts'

// expo-router is a peer only this entry needs; its types are not, so it is read structurally.
const { useSegments } = require('expo-router') as { useSegments(): string[] }

/* A group like (tabs) organizes files, not what someone sees. */
const isGroup = (segment: string): boolean => segment.startsWith('(') && segment.endsWith(')')

/**
 * Records a screen view whenever the route changes, named by its route, not its address:
 * `/notes/[id]` for every note, so screens add up instead of scattering by id.
 * Call it once in the root layout.
 */
export function useInvisitScreens(): void {
  const segments = useSegments()
  const name = `/${segments.filter((segment) => !isGroup(segment)).join('/')}`
  useEffect(() => {
    Invisit.screen(name)
  }, [name])
}
