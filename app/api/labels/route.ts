import { pool } from "@/lib/gmail/client"
import { gmailRoute } from "@/lib/gmail/route"
import type { Label } from "@/lib/gmail/types"
import { labelSchema } from "@/lib/validations/mail"

type RawLabel = Omit<Label, "unread"> & { threadsUnread?: number; messagesTotal?: number }

const COUNTED = new Set(["INBOX", "SPAM", "DRAFT"])

export const GET = gmailRoute(async (gmail) => {
  const { labels } = await gmail.request<{ labels: RawLabel[] }>("/labels")
  const wanted = labels.filter((l) => l.type === "user" || COUNTED.has(l.id))
  // La liste ne donne ni compteur ni couleur : il faut relire chaque libellé.
  const detailed = await pool(wanted, 10, (l) => gmail.request<RawLabel>(`/labels/${l.id}`))
  return {
    labels: detailed
      .map(({ id, name, type, color, threadsUnread, messagesTotal }): Label => ({ id, name, type, color, unread: threadsUnread ?? 0, total: id === "DRAFT" ? messagesTotal : undefined }))
      .sort((a, b) => a.name.localeCompare(b.name, "fr")),
  }
})

export const POST = gmailRoute(async (gmail, request) => {
  const input = labelSchema.parse(await request.json())
  return gmail.request<Label>("/labels", {
    method: "POST",
    body: { ...input, labelListVisibility: "labelShow", messageListVisibility: "show" },
  })
})
