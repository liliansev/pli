"use client"

import { useState } from "react"
import { CheckIcon, MinusIcon, PlusIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { DemoButton } from "@/components/site/demo-button"
import { Button } from "@/components/ui/button"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { euros, HOSTED, OFFERS, type Offer } from "@/lib/offers"
import { cn } from "@/lib/utils"

const MAX = 20
const offer = (id: Offer["id"]) => OFFERS.find((o) => o.id === id)!

/** Les trois offres. Hébergé mène : c'est la seule dont le prix dépend du nombre de comptes. */
export function Pricing() {
  const free = offer("libre")
  const team = offer("equipe")
  return (
    <div className="grid gap-4 lg:grid-cols-[minmax(0,1.45fr)_minmax(0,1fr)] lg:gap-5">
      <Hosted />

      <article className="relative isolate flex flex-col overflow-hidden rounded-[2rem] bg-chat p-6 sm:p-9">
        <Lining seed="chat" className="-z-10" />
        <h3 className="text-xl font-bold">{free.name}</h3>
        <p className="mt-5 font-display text-[length:var(--text-price)] leading-[0.85] font-extrabold tracking-[-0.05em]">{free.price}</p>
        <p className="mt-4 text-lg font-semibold">{free.unit}</p>
        <p className="mt-6 max-w-[40ch] text-[1.0625rem] text-pretty">{free.pitch}</p>
        <Points items={free.points} className="mt-6" />
        <div className="mt-auto pt-8">
          <Button asChild className="h-13 w-full rounded-2xl text-base font-semibold"><a href={free.action.href}>{free.action.label}</a></Button>
          <p className="mt-3 text-center text-[0.9375rem]">{free.note}</p>
        </div>
      </article>

      <article className="relative isolate grid gap-x-10 gap-y-7 overflow-hidden rounded-[2rem] bg-sidebar p-6 text-sidebar-foreground sm:p-9 md:grid-cols-2 lg:col-span-2 lg:grid-cols-[auto_minmax(0,1fr)_auto] lg:items-center">
        <Lining seed="equipe" className="-z-10 bg-sidebar-accent/70" />
        <div>
          <h3 className="text-xl font-bold text-sidebar-accent-foreground">{team.name}</h3>
          <p className="mt-3 font-display text-[length:var(--text-answer)] leading-none font-extrabold tracking-[-0.04em] text-sidebar-primary">{team.price}</p>
          <p className="mt-2 max-w-[24ch] font-semibold text-pretty text-sidebar-accent-foreground">HT, {team.unit}</p>
        </div>
        <div>
          <p className="max-w-[52ch] text-lg leading-snug font-semibold text-pretty text-sidebar-accent-foreground">{team.pitch}</p>
          <Points items={team.points} className="mt-4 xl:grid xl:grid-cols-2 xl:gap-x-8" />
        </div>
        <Button asChild className="h-13 rounded-2xl bg-signal px-7 text-base font-semibold text-signal-foreground hover:bg-signal/90 md:col-span-2 lg:col-span-1"><a href={team.action.href}>{team.action.label}</a></Button>
      </article>
    </div>
  )
}

function Hosted() {
  const [yearly, setYearly] = useState(false)
  const [accounts, setAccounts] = useState(1)
  const { name, pitch, points, action, closed } = offer("heberge")
  const total = accounts * (yearly ? HOSTED.year : HOSTED.month)
  return (
    <article className="relative isolate flex flex-col overflow-hidden rounded-[2rem] bg-signal p-6 text-signal-foreground selection:bg-signal-foreground selection:text-signal sm:p-9">
      <Lining seed="pli" className="-z-10 bg-[oklch(0.74_0.16_84/0.5)]" />
      <div className="flex flex-wrap items-center justify-between gap-4">
        <h3 className="flex flex-wrap items-center gap-3 text-xl font-bold">{name}{closed ? <span className="rounded-full border-2 border-dashed border-signal-foreground/60 px-3 py-1 text-sm font-semibold">{closed.label}</span> : null}</h3>
        <ToggleGroup type="single" value={yearly ? "an" : "mois"} onValueChange={(v) => v && setYearly(v === "an")} aria-label="Rythme de paiement" spacing={1} className="rounded-full bg-signal-foreground/10 p-1">
          {([["mois", "Par mois", ""], ["an", "Par an", ", 2 mois offerts"]] as const).map(([id, title, bonus]) => (
            <ToggleGroupItem key={id} value={id} className="h-11 rounded-full px-4 text-[0.9375rem] font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground max-[24rem]:px-3 max-[24rem]:text-sm data-[state=on]:bg-signal-foreground data-[state=on]:text-signal data-[state=on]:hover:bg-signal-foreground"><span>{title}<span className="max-[22rem]:sr-only">{bonus}</span></span></ToggleGroupItem>
          ))}
        </ToggleGroup>
      </div>

      <div className="mt-7 flex flex-wrap items-end gap-x-5 gap-y-3">
        <p className="font-display text-[length:var(--text-price)] leading-[0.85] font-extrabold tracking-[-0.05em] tabular-nums">{euros(yearly ? HOSTED.year / 12 : HOSTED.month)}</p>
        <p className="text-lg leading-snug font-semibold">par mois et par compte<span className="block font-medium">{yearly ? `soit ${euros(HOSTED.year)} payés une fois par an` : "sans engagement"}</span></p>
      </div>

      <div className="mt-8 flex flex-wrap items-center gap-x-6 gap-y-4 rounded-3xl bg-background/95 p-4 text-foreground sm:p-5">
        <div className="flex items-center gap-1">
          <Button variant="secondary" size="icon" className="size-11 rounded-full" aria-label="Enlever un compte" disabled={accounts === 1} onClick={() => setAccounts((n) => Math.max(1, n - 1))}><MinusIcon /></Button>
          <span className="w-10 text-center font-display text-2xl font-extrabold tabular-nums">{accounts}</span>
          <Button variant="secondary" size="icon" className="size-11 rounded-full" aria-label="Ajouter un compte" disabled={accounts === MAX} onClick={() => setAccounts((n) => Math.min(MAX, n + 1))}><PlusIcon /></Button>
        </div>
        <p className="text-[1.0625rem] font-semibold">{accounts > 1 ? "comptes Gmail" : "compte Gmail"}</p>
        <p aria-live="polite" className="ml-auto text-right text-lg font-bold tabular-nums"><span className="sr-only">Total : </span>{euros(total)} {yearly ? "par an" : "par mois"}</p>
      </div>

      <p className="mt-7 max-w-[46ch] text-lg leading-snug font-semibold text-pretty">{pitch}</p>
      <Points items={points} className="mt-4" />

      <div className="mt-auto flex flex-wrap items-center gap-3 pt-8">
        <DemoButton className="h-13 rounded-2xl bg-signal-foreground px-7 text-base font-semibold text-signal hover:bg-signal-foreground/90 max-sm:w-full" />
        <Button asChild variant="outline" className="h-13 rounded-2xl border-signal-foreground/70 bg-transparent px-6 text-base font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground max-sm:w-full"><a href={action.href}>{action.label}</a></Button>
      </div>
      {closed ? <p className="mt-3 text-[0.9375rem] font-medium text-pretty">{closed.reason}</p> : null}
    </article>
  )
}

function Points({ items, className }: { items: string[]; className?: string }) {
  return (
    <ul className={cn("flex flex-col gap-2 text-[1.0625rem]", className)}>
      {items.map((point) => <li key={point} className="flex gap-2.5 text-pretty"><CheckIcon aria-hidden className="mt-1 size-4.5 shrink-0" strokeWidth={2.75} /> {point}</li>)}
    </ul>
  )
}
