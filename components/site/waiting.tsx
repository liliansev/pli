"use client"

import { useEffect, useRef, useState } from "react"
import { CheckIcon, ClockIcon } from "lucide-react"
import { MailAvatar } from "@/components/mail/avatar"
import { OpenEnvelope } from "@/components/mail/lining"
import { glued } from "@/components/site/exchange"
import { Button } from "@/components/ui/button"

type Item = { id: string; name: string; email: string; date: string; text: string; /** Une question courte, que Pli repère toute seule. */ quick?: boolean }

/** Trois rubriques de l'accueil de l'app Mac, avec les personnes de la boîte de démonstration. */
const PARTS: { title: string; items: Item[] }[] = [
  { title: "Rappels", items: [{ id: "verdier", name: "Cabinet Verdier", email: "accueil@cabinet-verdier.example", date: "09:00", text: "Toujours pas de réponse : vous pouvez me confirmer la date limite ?" }] },
  {
    title: "À répondre",
    items: [
      { id: "karim", name: "Karim Benali", email: "karim@studio-lumen.example", date: "10:13", text: "Tu valides la maquette avant jeudi ?" },
      { id: "sofia", name: "Sofia Nunes", email: "sofia@atelier-nunes.example", date: "06:08", text: "Quel serait ton tarif pour un logo et une charte ?", quick: true },
    ],
  },
  { title: "À relancer", items: [{ id: "helene", name: "Hélène Roche", email: "helene.roche@courriel.example", date: "il y a 5 jours", text: "On se retrouve à quelle heure samedi ?" }] },
]

const TOTAL = PARTS.flatMap((part) => part.items).length

/** Les mêmes phrases que dans l'app. */
function summary([back, answers, chases]: number[]) {
  if (!back && !answers && !chases) return "Rien ne t'attend pour l'instant."
  return [
    back ? "Un rappel est revenu." : "",
    answers === 0 ? "" : answers === 1 ? "Une personne attend ta réponse." : `${answers} personnes attendent ta réponse.`,
    chases ? `Une ${answers ? "autre" : "personne"} ne t'a pas répondu.` : "",
  ].filter(Boolean).join(" ")
}

/** L'accueil de Pli, à vider soi-même : c'est le geste qui vend l'app, autant le faire essayer. */
export function Waiting() {
  const [gone, setGone] = useState<Record<string, "done" | "later">>({})
  const box = useRef<HTMLDivElement>(null)
  const moved = useRef(false)

  const parts = PARTS.map((part) => ({ ...part, items: part.items.filter((item) => !gone[item.id]) }))
  const later = Object.values(gone).filter((how) => how === "later").length
  const empty = Object.keys(gone).length === TOTAL

  const settle = (id: string, how: "done" | "later") => {
    moved.current = true
    setGone((before) => ({ ...before, [id]: how }))
  }

  const restart = () => {
    moved.current = true
    setGone({})
  }

  // La ligne disparaît avec son bouton : le clavier reprend sur la suivante.
  useEffect(() => {
    if (!moved.current) return
    moved.current = false
    box.current?.querySelector<HTMLButtonElement>("button")?.focus({ preventScroll: true })
  }, [gone])

  return (
    <div ref={box} className="flex min-h-[40rem] flex-col rounded-[1.75rem] border bg-background p-5 shadow-xl shadow-[oklch(0.2_0_0/0.1)] sm:min-h-[36rem] sm:p-7">
      <p className="font-display text-2xl font-extrabold tracking-tight">Bonjour Camille</p>
      <p aria-live="polite" className="mt-1 text-[1.0625rem] text-muted-foreground">{summary(parts.map((part) => part.items.length))}</p>
      {empty ? (
        <div className="flex flex-1 flex-col items-center justify-center gap-6 pt-4 text-center motion-safe:animate-in motion-safe:fade-in">
          <OpenEnvelope />
          {later ? <p className="flex items-center gap-2 text-[1.0625rem]"><ClockIcon aria-hidden className="size-4.5" /> {later === 1 ? "1 rappel prévu" : `${later} rappels prévus`}</p> : null}
          <Button variant="secondary" className="h-11 rounded-xl px-5 text-base" onClick={restart}>Recommencer</Button>
        </div>
      ) : (
        parts.map((part) => part.items.length ? (
          <section key={part.title} aria-label={part.title} className="mt-6">
            <h3 className="font-semibold">{part.title}</h3>
            <ul className="mt-1">
              {part.items.map((item) => (
                <li key={item.id} className="grid grid-cols-[auto_minmax(0,1fr)_auto] items-center gap-x-3 py-2.5">
                  <MailAvatar kind="person" people={[{ name: item.name, email: item.email }]} className="size-11" />
                  <p className="flex min-w-0 flex-col justify-between gap-x-3 leading-tight sm:flex-row sm:items-baseline"><span className="font-semibold">{item.name}{item.quick ? <span className="ml-2 inline-block rounded-full bg-secondary px-2.5 py-0.5 text-sm">2 min</span> : null}</span><span className="text-sm text-muted-foreground tabular-nums">{item.date}</span></p>
                  <div className="flex gap-1">
                    <Button variant="ghost" size="icon" title="Me le rappeler" aria-label={`Me rappeler la question de ${item.name}`} className="size-11 rounded-full" onClick={() => settle(item.id, "later")}><ClockIcon className="size-5" /></Button>
                    <Button variant="secondary" size="icon" title="C'est bon" aria-label={`C'est bon pour ${item.name}`} className="size-11 rounded-full" onClick={() => settle(item.id, "done")}><CheckIcon className="size-5" /></Button>
                  </div>
                  <p className="col-start-2 col-end-4 text-pretty sm:col-end-3 sm:-mt-2.5">{glued(item.text)}</p>
                </li>
              ))}
            </ul>
          </section>
        ) : null)
      )}
      <p className="mt-auto max-w-[56ch] pt-7 text-[1.0625rem] text-pretty">C&apos;est l&apos;accueil de Pli. L&apos;horloge remet à plus tard, la coche retire la ligne, et « 2 min » repère ce qui se règle vite. Une question tournée autrement peut lui échapper.</p>
    </div>
  )
}
