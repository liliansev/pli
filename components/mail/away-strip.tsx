"use client"

import { format } from "date-fns"
import { fr } from "date-fns/locale"
import { ChevronRightIcon, PlaneIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { useMail } from "@/components/mail/context"
import { useAway } from "@/hooks/use-mailbox"

/** Gmail répond à ma place : tant que ça dure, la liste le rappelle. */
export function AwayStrip() {
  const { openSettings } = useMail()
  const away = useAway()
  if (!away) return null
  return (
    <Button
      variant="ghost"
      onClick={() => openSettings({ tab: "vacation" })}
      className="h-11 w-full shrink-0 justify-start gap-3 rounded-none border-y border-border bg-accent edge-3 text-accent-foreground hover:bg-accent dark:hover:bg-accent"
    >
      <PlaneIcon aria-hidden className="size-4.5" />
      <span className="min-w-0 flex-1 truncate text-left text-sm font-medium">
        Réponse d&apos;absence active{away.last ? ` jusqu'au ${format(away.last, "d MMMM", { locale: fr })}` : ""}
      </span>
      <ChevronRightIcon aria-hidden className="size-4 opacity-70" />
    </Button>
  )
}
