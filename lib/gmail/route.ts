import "server-only"
import { NextResponse, type NextRequest } from "next/server"
import { ZodError } from "zod"
import { getGmail, type Gmail } from "@/lib/gmail/client"
import { GmailError } from "@/lib/gmail/error"

type Context = { params: Promise<Record<string, string>> }

const MESSAGES: Record<number, string> = {
  400: "Gmail a refusé cette demande.",
  401: "Ta connexion Google a expiré. Reconnecte-toi.",
  403: "Gmail refuse l'accès à cette action.",
  404: "Cet élément n'existe plus dans Gmail.",
  409: "Un libellé porte déjà ce nom.",
  413: "Le message dépasse 25 Mo, la limite de Gmail.",
  429: "Trop de demandes à Gmail. Réessaie dans une minute.",
}

/** Enveloppe commune : accès à la boîte, erreurs lisibles, jamais de réponse mise en cache. */
export function gmailRoute(handler: (gmail: Gmail, request: NextRequest, params: Record<string, string>) => Promise<unknown>) {
  return async (request: NextRequest, context: Context) => {
    try {
      const gmail = await getGmail()
      if (!gmail) return NextResponse.json({ error: MESSAGES[401] }, { status: 401 })
      const result = await handler(gmail, request, await context.params)
      if (result instanceof Response) return result
      return NextResponse.json(result ?? { ok: true }, { headers: { "Cache-Control": "no-store" } })
    } catch (error) {
      if (error instanceof ZodError) {
        return NextResponse.json({ error: error.issues[0]?.message ?? "Demande invalide" }, { status: 400 })
      }
      if (error instanceof GmailError) {
        console.error(`Gmail ${error.status} : ${error.message}`)
        return NextResponse.json(
          { error: MESSAGES[error.status] ?? "Gmail ne répond pas. Réessaie.", detail: error.message },
          { status: error.status },
        )
      }
      console.error(error)
      return NextResponse.json({ error: "Une erreur inattendue est survenue." }, { status: 500 })
    }
  }
}
