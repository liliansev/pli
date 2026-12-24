import { gmailRoute } from "@/lib/gmail/route"
import type { Me, SendAs } from "@/lib/gmail/types"

export const GET = gmailRoute(async (gmail): Promise<Me> => {
  const [profile, { sendAs }] = await Promise.all([
    gmail.request<{ emailAddress: string; historyId: string }>("/profile"),
    gmail.request<{ sendAs: SendAs[] }>("/settings/sendAs"),
  ])
  const email = profile.emailAddress.toLowerCase()
  return {
    email,
    name: sendAs.find((s) => s.isPrimary)?.displayName || gmail.name,
    historyId: profile.historyId,
    aliases: [...new Set([email, ...sendAs.map((s) => s.sendAsEmail.toLowerCase())])],
    demo: gmail.demo,
  }
})
