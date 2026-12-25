import { DownloadIcon } from "lucide-react"
import { DemoButton } from "@/components/site/demo-button"
import { Button } from "@/components/ui/button"
import { MAC_CODE_URL, MAC_DOWNLOAD_URL } from "@/lib/site"
import { cn } from "@/lib/utils"

const FULL = "h-14 rounded-2xl bg-signal-foreground px-7 text-lg font-semibold text-signal hover:bg-signal-foreground/90"
const LINE = "h-14 rounded-2xl border-signal-foreground/70 bg-transparent px-6 text-lg font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground"

/** Les deux boutons du site. Dès que `MAC_DOWNLOAD_URL` est rempli, télécharger passe devant et la démo prend la seconde place. */
export function Actions({ className }: { className?: string }) {
  return (
    <div className={cn("flex flex-col gap-2.5 sm:flex-row", className)}>
      {MAC_DOWNLOAD_URL ? (
        <>
          <Button asChild className={FULL}><a href={MAC_DOWNLOAD_URL}><DownloadIcon aria-hidden className="size-5" /> Télécharger pour Mac</a></Button>
          <DemoButton variant="outline" className={LINE} />
        </>
      ) : (
        <>
          <DemoButton className={FULL} />
          <Button asChild variant="outline" className={LINE}><a href={MAC_CODE_URL}>Voir le code</a></Button>
        </>
      )}
    </div>
  )
}
