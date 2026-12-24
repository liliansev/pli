import "server-only"
import type { NextRequest } from "next/server"
import { GmailError } from "@/lib/gmail/error"
import { outgoingSchema } from "@/lib/validations/mail"

const LIMIT = 25 * 1024 * 1024

/** Lit un envoi : champ « data » (JSON) et fichiers. */
export async function readOutgoing(request: NextRequest) {
  const form = await request.formData()
  const input = outgoingSchema.parse(JSON.parse(String(form.get("data") ?? "{}")))
  const files = form.getAll("files").filter((f): f is File => f instanceof File)
  if (files.reduce((sum, f) => sum + f.size, 0) > LIMIT) throw new GmailError(413, "Pièces jointes trop lourdes")
  return {
    input,
    files: await Promise.all(
      files.map(async (file) => ({
        filename: file.name,
        content: Buffer.from(await file.arrayBuffer()),
        contentType: file.type || "application/octet-stream",
      })),
    ),
  }
}
