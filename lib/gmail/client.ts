import "server-only"
import { cookies, headers } from "next/headers"
import { auth } from "@/lib/auth"
import { googleReady } from "@/lib/env"
import { GmailError } from "@/lib/gmail/error"
import { demoRequest } from "@/lib/gmail/demo/server"
import { DEMO_COOKIE } from "@/lib/gmail/demo/cookie"

const BASE = "https://gmail.googleapis.com/gmail/v1/users/me"
const UPLOAD = "https://gmail.googleapis.com/upload/gmail/v1/users/me"
const INLINE_LIMIT = 3_000_000

export type GmailInit = {
  method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE"
  query?: Record<string, string | number | boolean | string[] | undefined>
  body?: unknown
  /** Message MIME à joindre. Au-delà de quelques Mo, passe par le point d'envoi volumineux de Gmail. */
  mime?: { raw: Buffer; wrap: (message: { raw?: string; threadId?: string }) => unknown; threadId?: string }
}

export type Gmail = {
  demo: boolean
  name: string
  request: <T>(path: string, init?: GmailInit) => Promise<T>
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

function buildQuery(query: GmailInit["query"]) {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query ?? {})) {
    if (value === undefined) continue
    for (const item of Array.isArray(value) ? value : [value]) params.append(key, String(item))
  }
  const text = params.toString()
  return text ? `?${text}` : ""
}

function buildBody({ body, mime }: GmailInit): { type?: string; payload?: BodyInit; upload: boolean } {
  if (mime && mime.raw.length > INLINE_LIMIT) {
    const boundary = `pli_${crypto.randomUUID()}`
    const head = `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${JSON.stringify(
      mime.wrap({ threadId: mime.threadId }),
    )}\r\n--${boundary}\r\nContent-Type: message/rfc822\r\n\r\n`
    const payload = Buffer.concat([Buffer.from(head), mime.raw, Buffer.from(`\r\n--${boundary}--`)])
    return { type: `multipart/related; boundary=${boundary}`, payload: new Uint8Array(payload), upload: true }
  }
  const json = mime ? mime.wrap({ raw: mime.raw.toString("base64url"), threadId: mime.threadId }) : body
  if (json === undefined) return { upload: false }
  return { type: "application/json", payload: JSON.stringify(json), upload: false }
}

async function googleRequest<T>(token: string, path: string, init: GmailInit = {}): Promise<T> {
  const { type, payload, upload } = buildBody(init)
  const query = upload ? { ...init.query, uploadType: "multipart" } : init.query
  const url = `${upload ? UPLOAD : BASE}${path}${buildQuery(query)}`
  for (let attempt = 0; ; attempt++) {
    const response = await fetch(url, {
      method: init.method ?? "GET",
      headers: {
        Authorization: `Bearer ${token}`,
        ...(type ? { "Content-Type": type } : {}),
      },
      body: payload,
      cache: "no-store",
    })
    if (response.ok) {
      const text = await response.text()
      return (text ? JSON.parse(text) : undefined) as T
    }

    const detail = (await response.json().catch(() => null)) as {
      error?: { message?: string; errors?: { reason?: string }[] }
    } | null
    const reason = detail?.error?.errors?.[0]?.reason ?? ""
    const limited = response.status === 429 || (response.status === 403 && /rateLimit/i.test(reason))
    // Un envoi n'est rejoué que sur une limite de débit : là, Gmail n'a rien traité.
    const retryable = limited || (response.status >= 500 && (init.method ?? "GET") === "GET")
    // Le quota se compte à la minute : insister longtemps ici ne sert à rien, le navigateur reprendra plus tard.
    if (retryable && attempt < (limited ? 1 : 3)) {
      await wait(300 * 2 ** attempt + Math.random() * 200)
      continue
    }
    throw new GmailError(limited ? 429 : response.status, detail?.error?.message ?? `Gmail a répondu ${response.status}`)
  }
}

/** Renvoie l'accès à la boîte : la vraie si connecté, la démo si son cookie est posé, sinon null. */
export async function getGmail(): Promise<Gmail | null> {
  const demoId = (await cookies()).get(DEMO_COOKIE)?.value
  if (demoId) {
    return {
      demo: true,
      name: "Camille Roche",
      request: <T>(path: string, init: GmailInit = {}) => demoRequest(demoId, path, init) as Promise<T>,
    }
  }
  if (!googleReady) return null

  const requestHeaders = await headers()
  const session = await auth.api.getSession({ headers: requestHeaders })
  if (!session) return null

  let token: string
  try {
    const result = await auth.api.getAccessToken({ headers: requestHeaders, body: { useAccountCookie: true } })
    token = result.accessToken
  } catch (error) {
    console.error("Jeton Google illisible ou expiré", error)
    return null
  }
  if (!token) return null
  return {
    demo: false,
    name: session.user.name,
    request: (path, init) => googleRequest(token, path, init),
  }
}

/** Exécute des tâches avec un parallélisme borné, pour rester sous le quota Gmail. */
export async function pool<T, R>(items: T[], size: number, task: (item: T) => Promise<R>): Promise<R[]> {
  const results = new Array<R>(items.length)
  let next = 0
  await Promise.all(
    Array.from({ length: Math.min(size, items.length) }, async () => {
      while (next < items.length) {
        const index = next++
        results[index] = await task(items[index])
      }
    }),
  )
  return results
}
