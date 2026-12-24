import { gmailRoute } from "@/lib/gmail/route"
import type { Vacation } from "@/lib/gmail/types"
import { vacationSchema } from "@/lib/validations/mail"

export const PUT = gmailRoute(async (gmail, request) =>
  gmail.request<Vacation>("/settings/vacation", { method: "PUT", body: vacationSchema.parse(await request.json()) }),
)
