import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"

/** Fin de page : la démo, un aperçu sans compte. */
export function TryDemo() {
  return (
    <section className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
      <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
      <div className="relative mx-auto flex max-w-7xl flex-col items-start gap-8 edge-5 py-[var(--spacing-section)] md:edge-8 lg:flex-row lg:items-end lg:justify-between">
        <div>
          <h2 className="max-w-[16ch] font-display text-[length:var(--text-hero)] leading-none font-extrabold tracking-[-0.035em] text-balance">Essaie Pli sans compte</h2>
          <p className="mt-5 max-w-[48ch] text-[length:var(--text-lead)] font-medium text-pretty">La démo ouvre la boîte d&apos;une personne inventée dans ton navigateur. C&apos;est un aperçu : l&apos;app Mac est un peu différente. Aucun e-mail n&apos;est vraiment envoyé.</p>
        </div>
        <Actions className="shrink-0 max-sm:w-full"><Link href="/#prix">Revoir le prix</Link></Actions>
      </div>
    </section>
  )
}
