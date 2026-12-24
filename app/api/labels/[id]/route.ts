import { gmailRoute } from "@/lib/gmail/route"
import type { Label } from "@/lib/gmail/types"
import { idSchema, labelSchema } from "@/lib/validations/mail"

export const PATCH = gmailRoute(async (gmail, request, params) =>
  gmail.request<Label>(`/labels/${idSchema.parse(params.id)}`, {
    method: "PATCH",
    body: labelSchema.parse(await request.json()),
  }),
)

export const DELETE = gmailRoute((gmail, _request, params) =>
  gmail.request(`/labels/${idSchema.parse(params.id)}`, { method: "DELETE" }),
)
