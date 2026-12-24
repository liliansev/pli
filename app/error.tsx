"use client"

import { useEffect } from "react"
import { Lining } from "@/components/mail/lining"
import { Button } from "@/components/ui/button"

export default function ErrorPage({ error, reset }: { error: Error; reset: () => void }) {
  useEffect(() => console.error(error), [error])
  return (
    <main className="relative flex min-h-dvh items-center justify-center bg-chat p-4">
      <Lining seed="erreur" />
      <div className="relative w-full max-w-md rounded-3xl bg-background px-6 py-10 text-center shadow-bubble">
        <h1 className="text-2xl font-bold tracking-tight">L&apos;affichage s&apos;est interrompu</h1>
        <p className="mx-auto mt-2 max-w-[36ch] text-pretty text-muted-foreground">Tes messages sont en sécurité dans Gmail. Relance l&apos;affichage pour continuer.</p>
        <Button onClick={reset} className="mt-6 h-11 rounded-xl px-5 text-base">Relancer</Button>
      </div>
    </main>
  )
}
