import { ImageResponse } from "next/og"

export const size = { width: 180, height: 180 }
export const contentType = "image/png"

export default function AppleIcon() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", alignItems: "center", justifyContent: "center", background: "#1c2f6b" }}>
        <svg width="140" height="140" viewBox="8 12 48 48">
          <path d="M12 25a8 8 0 0 1 8-8h24a8 8 0 0 1 8 8v15a8 8 0 0 1-8 8H26l-9 7c-1.200.900-3 .100-3-1.500V46a8 8 0 0 1-2-6z" fill="#fbd22f" />
          <path d="M16 25l13 10.500a5 5 0 0 0 6 0L48 25" fill="none" stroke="#1c2f6b" strokeWidth="4" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </div>
    ),
    size,
  )
}
