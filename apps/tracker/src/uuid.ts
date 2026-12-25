const HEX: string[] = []
for (let index = 0; index < 256; index += 1) HEX.push(index.toString(16).padStart(2, '0'))

let lastMillisecond = -1
let counter = 0

export function uuidV7(): string {
  const millisecond = Date.now()

  if (millisecond === lastMillisecond) {
    counter = (counter + 1) & 0xfff
  } else {
    lastMillisecond = millisecond
    counter = 0
  }

  const bytes = crypto.getRandomValues(new Uint8Array(16))
  const time = Math.max(0, Math.floor(millisecond))

  bytes[0] = Math.floor(time / 2 ** 40) & 0xff
  bytes[1] = Math.floor(time / 2 ** 32) & 0xff
  bytes[2] = Math.floor(time / 2 ** 24) & 0xff
  bytes[3] = Math.floor(time / 2 ** 16) & 0xff
  bytes[4] = Math.floor(time / 2 ** 8) & 0xff
  bytes[5] = time & 0xff

  bytes[6] = 0x70 | ((counter >> 8) & 0x0f)
  bytes[7] = counter & 0xff
  bytes[8] = 0x80 | ((bytes[8] ?? 0) & 0x3f)

  const hex = (index: number): string => HEX[bytes[index] ?? 0] ?? '00'

  return (
    `${hex(0)}${hex(1)}${hex(2)}${hex(3)}-${hex(4)}${hex(5)}-${hex(6)}${hex(7)}-` +
    `${hex(8)}${hex(9)}-${hex(10)}${hex(11)}${hex(12)}${hex(13)}${hex(14)}${hex(15)}`
  )
}
