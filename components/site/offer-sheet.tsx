import { CheckIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { Button } from "@/components/ui/button"
import { CRITERIA, OFFERS, type Offer } from "@/lib/offers"
import { cn } from "@/lib/utils"

const STAMPS: Record<Offer["id"], string> = {
  libre: "bg-secondary text-secondary-foreground [--ink:var(--lining)]",
  heberge: "bg-signal text-signal-foreground [--ink:oklch(0.74_0.16_84/0.55)]",
  equipe: "bg-sidebar text-sidebar-primary [--ink:var(--sidebar-accent)]",
}

/**
 * Une planche de trois timbres : une seule feuille, séparée par ses perforations.
 * Côte à côte, les lignes des trois offres s'alignent (subgrid) ; plus étroit, elles s'empilent.
 */
export function OfferSheet({ compare = false, heading: Heading = "h3" }: { /** Remplace les points forts par les lignes de comparaison. */ compare?: boolean; heading?: "h2" | "h3" }) {
  return (
    <ul className="rounded-[1.75rem] bg-bubble shadow-bubble lg:grid lg:grid-cols-3">
      {OFFERS.map((offer) => (
        <li key={offer.id} className={cn("perforated relative grid content-start gap-y-5 px-5 py-8 sm:px-8 md:grid-cols-[11rem_minmax(0,1fr)] md:gap-x-10 lg:grid-cols-1 lg:grid-rows-subgrid lg:gap-y-6 lg:py-10", compare ? "lg:row-span-10" : "lg:row-span-4")}>
          <div className="md:row-span-3 lg:row-span-1">
            <div className={cn("stamp relative w-44", STAMPS[offer.id])}>
              <Lining seed={offer.id} className="bg-(--ink)" />
              <div className="relative flex aspect-[5/4] flex-col justify-between p-2">
                <Heading className="text-base font-bold">{offer.name}</Heading>
                <p><span className="block font-display text-[2.75rem] leading-none font-extrabold tracking-tight tabular-nums">{offer.price}</span><span className="mt-1.5 block text-sm font-semibold">{offer.unit}</span></p>
              </div>
            </div>
            <p className="mt-3 max-w-[24ch] text-[0.9375rem] font-medium text-pretty">{offer.note}</p>
          </div>
          <p className="max-w-[46ch] text-lg leading-snug font-semibold text-pretty">{offer.pitch}</p>
          {compare ? null : (
            <ul className="flex flex-col gap-2">
              {offer.points.map((point) => <li key={point} className="flex gap-2.5 text-pretty"><CheckIcon aria-hidden className="mt-1 size-4 shrink-0 text-primary" /> {point}</li>)}
            </ul>
          )}
          <div className="flex flex-col gap-2.5">
            <Button asChild variant={offer.status ? "outline" : "default"} className="h-12 rounded-xl px-6 text-base font-semibold sm:w-56 lg:w-full"><a href={offer.action.href}>{offer.action.label}</a></Button>
            {offer.status ? <p className="max-w-[40ch] text-[0.9375rem] text-pretty text-muted-foreground">{offer.status}</p> : null}
          </div>
          {compare ? (
            <dl className="mt-1 md:col-start-2 lg:col-start-auto lg:row-span-7 lg:grid lg:grid-rows-subgrid lg:gap-y-0">
              {CRITERIA.map((name) => (
                <div key={name} className="border-t py-3.5">
                  <dt className="text-sm text-muted-foreground">{name}</dt>
                  <dd className="mt-0.5 font-semibold text-pretty">{offer.details[name]}</dd>
                </div>
              ))}
            </dl>
          ) : null}
        </li>
      ))}
    </ul>
  )
}
