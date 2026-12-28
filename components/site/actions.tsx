import Link from "next/link"
import { Button } from "@/components/ui/button"
import { BUY_URL } from "@/lib/offer"
import { cn } from "@/lib/utils"

const SIZE = "h-14 rounded-2xl px-7 text-lg font-semibold"
const FULL = "bg-signal-foreground text-signal hover:bg-signal-foreground/90"
const LINE = "border-signal-foreground/70 bg-transparent text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground"

/** Le geste principal du site, posé sur le jaune. Dès que `BUY_URL` est rempli, acheter passe devant et le prix prend la seconde place. */
export function Actions({ className }: { className?: string }) {
  return (
    <div className={cn("flex flex-col gap-2.5 sm:flex-row sm:flex-wrap", className)}>
      {BUY_URL ? <Button asChild className={cn(SIZE, FULL)}><a href={BUY_URL}>Acheter Pli</a></Button> : null}
      <Button asChild variant={BUY_URL ? "outline" : "default"} className={cn(SIZE, BUY_URL ? LINE : FULL)}><Link href="/#prix">Voir le prix</Link></Button>
    </div>
  )
}
