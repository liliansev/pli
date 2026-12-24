import { gmailRoute } from "@/lib/gmail/route"
import type { SendAs } from "@/lib/gmail/types"
import { signatureSchema } from "@/lib/validations/mail"

export const PATCH = gmailRoute(async (gmail, request) => {
  const { email, signature } = signatureSchema.parse(await request.json())
  return gmail.request<SendAs>(`/settings/sendAs/${encodeURIComponent(email)}`, { method: "PATCH", body: { signature } })
})
