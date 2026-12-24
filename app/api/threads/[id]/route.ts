import { toThread } from "@/lib/gmail/parse"
import { gmailRoute } from "@/lib/gmail/route"
import type { RawThread } from "@/lib/gmail/types"
import { idSchema } from "@/lib/validations/mail"

export const GET = gmailRoute(async (gmail, _request, params) => {
  const id = idSchema.parse(params.id)
  return toThread(await gmail.request<RawThread>(`/threads/${id}`, { query: { format: "full" } }))
})
