import { Lining } from "@/components/mail/lining"
import { DemoButton } from "@/components/site/demo-button"

/** Fin de page : la démo, sans compte. */
export function TryDemo() {
  return (
    <section className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
      <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
      <div className="relative mx-auto flex max-w-7xl flex-col items-start gap-8 edge-5 py-[var(--spacing-section)] md:flex-row md:items-end md:justify-between md:edge-8">
        <div>
          <h2 className="max-w-[16ch] font-display text-[length:var(--text-hero)] leading-none font-extrabold tracking-[-0.035em] text-balance">Essaie avant de connecter.</h2>
          <p className="mt-5 max-w-[44ch] text-[length:var(--text-lead)] font-medium text-pretty">La démo ouvre la boîte d&apos;une personne inventée, sans compte à créer. Tout y marche, mais aucun e-mail n&apos;est vraiment envoyé.</p>
        </div>
        <DemoButton className="h-13 shrink-0 rounded-2xl bg-signal-foreground px-7 text-base font-semibold text-signal hover:bg-signal-foreground/90" />
      </div>
    </section>
  )
}
