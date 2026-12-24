import { gmailRoute } from "@/lib/gmail/route"
import { idSchema } from "@/lib/validations/mail"

export const DELETE = gmailRoute((gmail, _request, params) =>
  gmail.request(`/settings/filters/${idSchema.parse(params.id)}`, { method: "DELETE" }),
)
