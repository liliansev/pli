import "server-only"
import { pool, type Gmail } from "@/lib/gmail/client"
import { GmailError } from "@/lib/gmail/error"
import { META_HEADERS, toMessage, toSummary } from "@/lib/gmail/parse"
import type { Message, RawMessage, RawThread, ThreadSummary } from "@/lib/gmail/types"

/**
 * Lit une série d'éléments. Un élément supprimé entre-temps est ignoré ; si Gmail demande de ralentir,
 * ce qui est déjà lu est rendu et le reste revient dans `missing`, à redemander plus tard.
 */
async function readAll<T>(ids: string[], read: (id: string) => Promise<T>): Promise<{ found: T[]; missing: string[] }> {
  const missing: string[] = []
  const found = await pool(ids, 10, async (id) => {
    if (missing.length) {
      missing.push(id)
      return null
    }
    try {
      return await read(id)
    } catch (error) {
      if (error instanceof GmailError && error.status === 404) return null
      if (!(error instanceof GmailError && error.status === 429)) throw error
      missing.push(id)
      return null
    }
  })
  return { found: found.filter((item): item is Awaited<T> & {} => item !== null), missing }
}

export async function fetchSummaries(gmail: Gmail, ids: string[]): Promise<{ threads: ThreadSummary[]; missing: string[] }> {
  const { found, missing } = await readAll(ids, async (id) =>
    toSummary(await gmail.request<RawThread>(`/threads/${id}`, { query: { format: "metadata", metadataHeaders: META_HEADERS } })),
  )
  return { threads: found.filter((t) => t.messages.length), missing }
}

export async function fetchMessages(gmail: Gmail, ids: string[]): Promise<{ messages: Message[]; missing: string[] }> {
  const { found, missing } = await readAll(ids, async (id) =>
    toMessage(await gmail.request<RawMessage>(`/messages/${id}`, { query: { format: "full" } })),
  )
  return { messages: found, missing }
}
