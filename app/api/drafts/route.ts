import { pool } from "@/lib/gmail/client"
import { GmailError } from "@/lib/gmail/error"
import { readOutgoing } from "@/lib/gmail/form"
import { buildMime } from "@/lib/gmail/outgoing"
import { toMeta } from "@/lib/gmail/parse"
import { gmailRoute } from "@/lib/gmail/route"
import type { DraftSummary, RawMessage } from "@/lib/gmail/types"
import { pageSchema } from "@/lib/validations/mail"

type RawDraft = { id: string; message: RawMessage }

export const GET = gmailRoute(async (gmail, request) => {
  const { pageToken } = pageSchema.parse(Object.fromEntries(request.nextUrl.searchParams))
  const page = await gmail.request<{ drafts?: { id: string }[]; nextPageToken?: string }>("/drafts", { query: { maxResults: 20, pageToken } })
  const read = await pool(page.drafts ?? [], 8, async (d) => {
    try {
      return await gmail.request<RawDraft>(`/drafts/${d.id}`, { query: { format: "metadata" } })
    } catch (error) {
      // Envoyé ou supprimé entre la liste et la lecture.
      if (error instanceof GmailError && error.status === 404) return null
      throw error
    }
  })
  return {
    drafts: read
      .flatMap((d): DraftSummary[] => (d ? [{ id: d.id, message: toMeta(d.message) }] : []))
      .sort((a, b) => b.message.date - a.message.date),
    nextPageToken: page.nextPageToken,
  }
})

export const POST = gmailRoute(async (gmail, request) => {
  const { input, files } = await readOutgoing(request)
  const mime = await buildMime(gmail, input, files)
  return gmail.request<{ id: string }>("/drafts", {
    method: "POST",
    mime: { ...mime, wrap: (message) => ({ message }) },
  })
})
