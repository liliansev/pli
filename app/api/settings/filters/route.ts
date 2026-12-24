import { gmailRoute } from "@/lib/gmail/route"
import type { FilterRule } from "@/lib/gmail/types"
import { filterSchema } from "@/lib/validations/mail"

export const POST = gmailRoute(async (gmail, request) =>
  gmail.request<FilterRule>("/settings/filters", { method: "POST", body: filterSchema.parse(await request.json()) }),
)
