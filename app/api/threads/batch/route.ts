import { fetchSummaries } from "@/lib/gmail/summaries"
import { gmailRoute } from "@/lib/gmail/route"
import { idListSchema } from "@/lib/validations/mail"

export const GET = gmailRoute((gmail, request) =>
  fetchSummaries(gmail, idListSchema.parse(Object.fromEntries(request.nextUrl.searchParams)).ids),
)
