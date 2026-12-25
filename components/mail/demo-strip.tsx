"use client"

import { useState } from "react"
import Link from "next/link"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { api } from "@/lib/api"
import { closeLibrary } from "@/lib/mail/library"

/** Rappelle qu'on est chez Camille, et donne la suite : voir les offres, ou sortir. */
export function DemoStrip() {
  const [leaving, setLeaving] = useState(false)
  const leave = async () => {
    setLeaving(true)
    try {
      await api.stopDemo()
      await closeLibrary()
      window.location.assign("/")
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "La démo ne s'est pas fermée.")
      setLeaving(false)
    }
  }
  return (
    <aside aria-label="Démo" className="flex shrink-0 items-center gap-1 border-t bg-accent py-1 pr-1.5 pl-[calc(1rem+env(safe-area-inset-left))] text-sm text-accent-foreground solo:py-0 solo:pr-[calc(0.375rem+env(safe-area-inset-right))] duo:pb-[max(0.25rem,env(safe-area-inset-bottom))] flat:border-t-0 flat:pr-1.5 flat:pb-[max(0.25rem,env(safe-area-inset-bottom))]">
      <p className="min-w-0 flex-1 truncate font-semibold" title="Aucun e-mail n'est vraiment envoyé.">Boîte de démo</p>
      <Button asChild variant="ghost" className="h-11 rounded-lg px-2.5 font-semibold hover:bg-background/60 mouse:h-9"><Link href="/tarifs">Voir les offres</Link></Button>
      <Button variant="ghost" className="h-11 rounded-lg px-2.5 text-muted-foreground hover:bg-background/60 mouse:h-9" disabled={leaving} onClick={() => void leave()}>Quitter</Button>
    </aside>
  )
}
