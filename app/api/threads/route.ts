import { gmailRoute } from "@/lib/gmail/route"
import type { ThreadRef } from "@/lib/gmail/types"
import { threadListSchema } from "@/lib/validations/mail"

/** Seulement quels fils, et leur version : le navigateur ne redemande que ceux qu'il ne connaît pas. */
export const GET = gmailRoute(async (gmail, request) => {
  const input = threadListSchema.parse(Object.fromEntries(request.nextUrl.searchParams))
  const hidden = input.label === "SPAM" || input.label === "TRASH"
  const list = await gmail.request<{ threads?: ThreadRef[]; nextPageToken?: string }>("/threads", {
    query: {
      maxResults: input.max,
      labelIds: input.label,
      q: input.q || undefined,
      pageToken: input.pageToken,
      includeSpamTrash: hidden || undefined,
    },
  })
  return {
    threads: (list.threads ?? []).map(({ id, historyId }): ThreadRef => ({ id, historyId })),
    nextPageToken: list.nextPageToken,
  }
})
