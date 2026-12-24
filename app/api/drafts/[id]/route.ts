import { readOutgoing } from "@/lib/gmail/form"
import { buildMime } from "@/lib/gmail/outgoing"
import { toMessage } from "@/lib/gmail/parse"
import { gmailRoute } from "@/lib/gmail/route"
import type { Draft, RawMessage } from "@/lib/gmail/types"
import { idSchema } from "@/lib/validations/mail"

export const GET = gmailRoute(async (gmail, _request, params): Promise<Draft> => {
  const draft = await gmail.request<{ id: string; message: RawMessage }>(`/drafts/${idSchema.parse(params.id)}`, { query: { format: "full" } })
  return { id: draft.id, message: toMessage(draft.message) }
})

export const PUT = gmailRoute(async (gmail, request, params) => {
  const id = idSchema.parse(params.id)
  const { input, files } = await readOutgoing(request)
  const mime = await buildMime(gmail, input, files)
  return gmail.request<{ id: string }>(`/drafts/${id}`, {
    method: "PUT",
    mime: { ...mime, wrap: (message) => ({ message }) },
  })
})

export const DELETE = gmailRoute((gmail, _request, params) =>
  gmail.request(`/drafts/${idSchema.parse(params.id)}`, { method: "DELETE" }),
)
