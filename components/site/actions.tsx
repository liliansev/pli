import { DemoButton } from "@/components/site/demo-button"
import { Button } from "@/components/ui/button"
import { BUY_URL } from "@/lib/offer"
import { cn } from "@/lib/utils"

const SIZE = "h-14 rounded-2xl px-7 text-lg font-semibold"
/** `paper` se pose sur le jaune ou le blanc, `night` sur l'anthracite. */
const TONES = {
  paper: { full: "bg-signal-foreground text-signal hover:bg-signal-foreground/90", line: "border-signal-foreground/70 bg-transparent text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground" },
  night: { full: "bg-signal text-signal-foreground hover:bg-signal/90", line: "border-sidebar-foreground/60 bg-transparent text-sidebar-accent-foreground hover:bg-sidebar-accent hover:text-sidebar-accent-foreground" },
}

/** Le geste principal du site. Dès que `BUY_URL` est rempli, acheter passe devant et la démo prend la seconde place. */
export function Actions({ tone = "paper", className, children }: { tone?: keyof typeof TONES; className?: string; /** Second bouton tant que la vente n'est pas ouverte. */ children?: React.ReactNode }) {
  const { full, line } = TONES[tone]
  return (
    <div className={cn("flex flex-col gap-2.5 sm:flex-row sm:flex-wrap", className)}>
      {BUY_URL ? (
        <>
          <Button asChild className={cn(SIZE, full)}><a href={BUY_URL}>Acheter Pli</a></Button>
          <DemoButton variant="outline" className={cn(SIZE, line)} />
        </>
      ) : (
        <>
          <DemoButton className={cn(SIZE, full)} />
          {children ? <Button asChild variant="outline" className={cn(SIZE, line)}>{children}</Button> : null}
        </>
      )}
    </div>
  )
}
