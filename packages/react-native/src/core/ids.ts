type RandomSource = { getRandomValues?: (array: Uint8Array) => Uint8Array }

function randomBytes(length: number): Uint8Array {
  const bytes = new Uint8Array(length)
  const crypto = (globalThis as { crypto?: RandomSource }).crypto
  if (crypto?.getRandomValues) {
    try {
      return crypto.getRandomValues(bytes)
    } catch {
      // Some polyfills throw without a secure source.
    }
  }
  // Hermes has no crypto without a polyfill. These ids only need to be unique, not secret.
  for (let i = 0; i < length; i += 1) bytes[i] = Math.floor(Math.random() * 256)
  return bytes
}

const hex = (bytes: Uint8Array): string =>
  Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('')

/* A UUIDv7: the first 48 bits are the instant, so the server reads when a session started from its
   id, and ids sort by time. */
export function uuidv7(ms: number): string {
  const time = Math.max(0, Math.floor(ms)).toString(16).padStart(12, '0').slice(-12)
  const random = randomBytes(10)
  random[0] = (random[0]! & 0x0f) | 0x70
  random[2] = (random[2]! & 0x3f) | 0x80
  const tail = hex(random)
  return `${time.slice(0, 8)}-${time.slice(8, 12)}-${tail.slice(0, 4)}-${tail.slice(4, 8)}-${tail.slice(8, 20)}`
}

const ULID = /^[0-7][0-9A-HJKMNP-TV-Z]{25}$/
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/

export function isInstallId(value: unknown): value is string {
  return typeof value === 'string' && (UUID.test(value) || ULID.test(value))
}

const CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'

/* When an install id was minted: a UUIDv7's first 48 bits, or a ULID's (a Phase id) first 10
   characters. Null for an id that carries no time. */
export function installCreatedMs(id: string): number | null {
  if (ULID.test(id)) {
    let ms = 0
    for (const char of id.slice(0, 10)) ms = ms * 32 + CROCKFORD.indexOf(char)
    return ms
  }
  if (UUID.test(id) && id[14] === '7') return Number.parseInt(id.slice(0, 8) + id.slice(9, 13), 16)
  return null
}
