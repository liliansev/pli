import { gmailRoute } from "@/lib/gmail/route"
import type { FilterRule, SendAs, Vacation } from "@/lib/gmail/types"

export const GET = gmailRoute(async (gmail) => {
  const [vacation, { sendAs }, { filter = [] }] = await Promise.all([
    gmail.request<Partial<Vacation> & { responseBodyHtml?: string }>("/settings/vacation"),
    gmail.request<{ sendAs: SendAs[] }>("/settings/sendAs"),
    gmail.request<{ filter?: FilterRule[] }>("/settings/filters"),
  ])
  const plain =
    vacation.responseBodyPlainText ??
    (vacation.responseBodyHtml ?? "").replace(/<br\s*\/?>|<\/(div|p)>/gi, "\n").replace(/<[^>]+>/g, "").trim()
  return {
    vacation: {
      enableAutoReply: vacation.enableAutoReply ?? false,
      responseSubject: vacation.responseSubject ?? "",
      responseBodyPlainText: plain,
      restrictToContacts: vacation.restrictToContacts ?? false,
      startTime: vacation.startTime,
      endTime: vacation.endTime,
    } satisfies Vacation,
    sendAs,
    filters: filter,
  }
})
