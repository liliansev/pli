import { NextResponse } from "next/server"
import { DEMO_COOKIE } from "@/lib/gmail/demo/cookie"

export function POST() {
  const response = NextResponse.json({ ok: true })
  response.cookies.set(DEMO_COOKIE, crypto.randomUUID(), { httpOnly: true, sameSite: "lax", path: "/", maxAge: 60 * 60 * 24 })
  return response
}

export function DELETE() {
  const response = NextResponse.json({ ok: true })
  response.cookies.delete(DEMO_COOKIE)
  return response
}
