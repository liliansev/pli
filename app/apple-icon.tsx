import { readFile } from "node:fs/promises"
import { join } from "node:path"
import { ImageResponse } from "next/og"

export const size = { width: 180, height: 180 }
export const contentType = "image/png"

/** Le même dessin que `icon.svg`, sans ses coins ronds : l'iPhone arrondit lui-même. */
export default async function AppleIcon() {
  const drawing = (await readFile(join(process.cwd(), "app/icon.svg"), "utf8")).replace(' rx="232"', "")
  // eslint-disable-next-line @next/next/no-img-element -- dessiné par `next/og`, pas par la page
  return new ImageResponse(<img alt="" width={180} height={180} src={`data:image/svg+xml;base64,${Buffer.from(drawing).toString("base64")}`} />, size)
}
