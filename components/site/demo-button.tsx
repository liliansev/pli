"use client"

import { useState } from "react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { api } from "@/lib/api"
import { APP_PATH } from "@/lib/site"

export function DemoButton({ className, children = "Essayer la démo", ...props }: React.ComponentProps<typeof Button>) {
  const [busy, setBusy] = useState(false)
  const start = async () => {
    setBusy(true)
    try {
      await api.startDemo()
      window.location.assign(APP_PATH)
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "La démo n'a pas démarré.")
      setBusy(false)
    }
  }
  return <Button {...props} className={className} disabled={busy} onClick={() => void start()}>{busy ? "Ouverture…" : children}</Button>
}
