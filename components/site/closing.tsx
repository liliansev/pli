import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"
import { BUY_URL, NEWS, PRICE, REFUND } from "@/lib/offer"

/** Fin de page : l'offre en une phrase, et le même geste qu'en haut. */
export function Closing() {
  return (
    <section className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
      <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
      <div className="relative mx-auto flex max-w-7xl flex-col items-start gap-8 edge-5 py-[var(--spacing-section)] md:edge-8 lg:flex-row lg:items-end lg:justify-between">
        <div>
          <h2 className="max-w-[16ch] font-display text-[length:var(--text-hero)] leading-none font-extrabold tracking-[-0.035em] text-balance">{PRICE} une seule fois, et tu gardes Pli</h2>
          <p className="mt-5 max-w-[48ch] text-[length:var(--text-lead)] font-medium text-pretty">Aucun abonnement, et {NEWS} de nouveautés compris. {BUY_URL ? `Remboursé pendant ${REFUND} si Pli ne te va pas.` : "Pli n'est pas encore en vente. Le jour venu, tu pourras l'acheter ici."}</p>
        </div>
        <Actions className="shrink-0 max-sm:w-full" />
      </div>
    </section>
  )
}
