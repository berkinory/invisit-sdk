/* iPadOS Safari asks for desktop sites by default and then sends a Mac's user agent byte for
   byte. Macs have no touch screen, so a "Mac" with touch points is an iPad: the collector is told
   with touch=1 on each ingest address and counts the visit as one. */
export function isTouchMac(win: Window & typeof globalThis): boolean {
  const nav = win.navigator
  return /\bMacintosh\b/.test(nav?.userAgent ?? '') && (nav?.maxTouchPoints ?? 0) > 1
}

export function withTouch(url: string, touch: boolean | undefined): string {
  return touch ? `${url}${url.includes('?') ? '&' : '?'}touch=1` : url
}
