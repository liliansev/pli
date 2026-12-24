import { GmailError } from "@/lib/gmail/error"
import { gmailRoute } from "@/lib/gmail/route"
import type { SyncResult } from "@/lib/gmail/types"
import { z } from "zod"

const querySchema = z.object({ since: z.string().regex(/^\d+$/) })
const MAX_THREADS = 40

type History = { history?: { messages?: { threadId: string }[] }[]; historyId: string; nextPageToken?: string }

/** Ce qui a changé dans la boîte depuis le dernier passage. */
export const GET = gmailRoute(async (gmail, request): Promise<SyncResult> => {
  const { since } = querySchema.parse(Object.fromEntries(request.nextUrl.searchParams))
  const ids = new Set<string>()
  let historyId = since
  let pageToken: string | undefined
  try {
    do {
      const page: History = await gmail.request<History>("/history", { query: { startHistoryId: since, maxResults: 500, pageToken } })
      historyId = page.historyId
      pageToken = page.nextPageToken
      for (const entry of page.history ?? []) for (const m of entry.messages ?? []) ids.add(m.threadId)
    } while (pageToken && ids.size <= MAX_THREADS)
  } catch (error) {
    // Historique trop ancien : Gmail demande de tout relire.
    if (!(error instanceof GmailError && error.status === 404)) throw error
    pageToken = "expired"
  }
  if (pageToken || ids.size > MAX_THREADS) {
    const profile = await gmail.request<{ historyId: string }>("/profile")
    return { historyId: profile.historyId, changed: [], reset: true }
  }
  return { historyId, changed: [...ids], reset: false }
})
