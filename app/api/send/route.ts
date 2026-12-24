import { GmailError } from "@/lib/gmail/error"
import { readOutgoing } from "@/lib/gmail/form"
import { buildMime } from "@/lib/gmail/outgoing"
import { gmailRoute } from "@/lib/gmail/route"

export const maxDuration = 60

export const POST = gmailRoute(async (gmail, request) => {
  const { input, files } = await readOutgoing(request)
  if (!input.to.length && !input.cc.length && !input.bcc.length) throw new GmailError(400, "Aucun destinataire")
  const mime = await buildMime(gmail, input, files)
  if (input.draftId) {
    const { draftId } = input
    return gmail.request<{ id: string; threadId: string }>("/drafts/send", {
      method: "POST",
      mime: { ...mime, wrap: (message) => ({ id: draftId, message }) },
    })
  }
  return gmail.request<{ id: string; threadId: string }>("/messages/send", { method: "POST", mime })
})
