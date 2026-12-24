import { GmailError } from "@/lib/gmail/error"
import { toMessage } from "@/lib/gmail/parse"
import { gmailRoute } from "@/lib/gmail/route"
import type { RawMessage } from "@/lib/gmail/types"
import { attachmentSchema, idSchema } from "@/lib/validations/mail"

/** Seuls ces types s'affichent dans la page. Tout le reste se télécharge, pour qu'aucun fichier reçu ne s'exécute ici. */
const VIEWABLE = new Set(["image/png", "image/jpeg", "image/gif", "image/webp", "image/avif", "application/pdf"])

export const GET = gmailRoute(async (gmail, request, params) => {
  const messageId = idSchema.parse(params.id)
  const file = attachmentSchema.parse(Object.fromEntries(request.nextUrl.searchParams))
  const read = (id: string) => gmail.request<{ data: string }>(`/messages/${messageId}/attachments/${id}`)
  const { data } = await read(file.id).catch(async (error: unknown) => {
    if (!(error instanceof GmailError && (error.status === 400 || error.status === 404))) throw error
    // Gmail renouvelle ces identifiants : on retrouve le fichier par son nom dans le message.
    const message = toMessage(await gmail.request<RawMessage>(`/messages/${messageId}`, { query: { format: "full" } }))
    const current = message.attachments.find((a) => a.name === file.name && a.mime === file.mime)
    if (!current) throw error
    return read(current.id)
  })
  const viewable = file.inline === "1" && VIEWABLE.has(file.mime)
  return new Response(new Uint8Array(Buffer.from(data, "base64url")), {
    headers: {
      "Content-Type": VIEWABLE.has(file.mime) ? file.mime : "application/octet-stream",
      "Content-Disposition": `${viewable ? "inline" : "attachment"}; filename*=UTF-8''${encodeURIComponent(file.name)}`,
      "X-Content-Type-Options": "nosniff",
      "Cache-Control": "private, max-age=3600",
    },
  })
})
