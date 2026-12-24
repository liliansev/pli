import { gmailRoute } from "@/lib/gmail/route"
import type { MessageRef } from "@/lib/gmail/types"
import { threadListSchema } from "@/lib/validations/mail"

/** Quels messages précis répondent à une recherche : un fil ne dit pas lequel des siens a été trouvé. */
export const GET = gmailRoute(async (gmail, request) => {
  const { q, max } = threadListSchema.pick({ q: true, max: true }).parse(Object.fromEntries(request.nextUrl.searchParams))
  const list = await gmail.request<{ messages?: MessageRef[] }>("/messages", { query: { maxResults: max, q: q || undefined } })
  return { messages: (list.messages ?? []).map(({ id, threadId }): MessageRef => ({ id, threadId })) }
})
