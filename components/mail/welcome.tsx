"use client"

import { useState, useSyncExternalStore } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Lining, OpenEnvelope } from "@/components/mail/lining"
import { api } from "@/lib/api"
import { authClient } from "@/lib/auth-client"
import { APP_PATH, SITE_NAME } from "@/lib/site"

const noop = () => () => {}

export function Welcome({ googleReady, expired }: { googleReady: boolean; expired: boolean }) {
  const client = useQueryClient()
  const [busy, setBusy] = useState<"google" | "demo" | null>(null)

  const origin = useSyncExternalStore(noop, () => window.location.origin, () => "http://localhost:3000")

  const connect = async () => {
    setBusy("google")
    const { error } = await authClient.signIn.social({ provider: "google", callbackURL: APP_PATH })
    if (error) {
      toast.error("La connexion à Google n'a pas démarré. Réessaie.")
      setBusy(null)
    }
  }
  const demo = async () => {
    setBusy("demo")
    try {
      await api.startDemo()
      await client.resetQueries()
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "La démo n'a pas démarré.")
      setBusy(null)
    }
  }

  return (
    <main className="relative flex h-dvh items-center justify-center overflow-y-auto bg-sidebar pt-[calc(1rem+env(safe-area-inset-top))] pb-[calc(1rem+env(safe-area-inset-bottom))] edge-4">
      <Lining seed="pli" className="bg-sidebar-accent" />
      <div className="relative my-auto flex w-full max-w-md flex-col items-center rounded-3xl bg-background px-6 pt-10 pb-8 text-center shadow-2xl shadow-black/30 duo:px-10">
        <OpenEnvelope seed="pli" className="w-40" />
        <h1 className="mt-7 flat:mt-4 text-3xl font-bold tracking-tight">{SITE_NAME}</h1>
        <p className="mt-2 max-w-[34ch] text-pretty text-muted-foreground">
          {expired ? "Ta connexion Google a expiré. Reconnecte-toi pour retrouver tes discussions." : "Tes e-mails Gmail, comme une messagerie. Tu ouvres une personne, pas un fil."}
        </p>
        <div className="mt-7 flex w-full flex-col gap-2.5">
          {googleReady ? <Button className="h-12 w-full rounded-xl text-base" disabled={Boolean(busy)} onClick={() => void connect()}>{busy === "google" ? "Ouverture de Google…" : "Connecter Gmail"}</Button> : null}
          <Button variant={googleReady ? "outline" : "default"} className="h-12 w-full rounded-xl text-base" disabled={Boolean(busy)} onClick={() => void demo()}>{busy === "demo" ? "Ouverture…" : "Essayer la démo"}</Button>
        </div>
        {googleReady ? null : (
          <details className="group mt-6 w-full border-t pt-5 text-left text-sm">
            <summary className="flex min-h-11 list-none items-center justify-center rounded-lg font-semibold underline decoration-primary/40 underline-offset-4 [&::-webkit-details-marker]:hidden">Brancher mon vrai Gmail</summary>
            <ol className="mt-2 flex list-decimal flex-col gap-2 pl-5 text-pretty text-muted-foreground marker:font-semibold marker:text-foreground">
              <li>Sur console.cloud.google.com, crée un projet et active l&apos;API Gmail.</li>
              <li>Dans l&apos;écran de consentement, choisis « Externe » et ajoute ton adresse comme utilisateur test.</li>
              <li>Crée un ID client OAuth « Application Web » avec l&apos;URI de redirection <code className="font-mono text-xs break-all text-foreground">{origin}/api/auth/callback/google</code></li>
              <li>Copie <code className="font-mono text-xs text-foreground">.env.example</code> vers <code className="font-mono text-xs text-foreground">.env.local</code>, remplis les clés et relance l&apos;app.</li>
            </ol>
          </details>
        )}
      </div>
    </main>
  )
}
