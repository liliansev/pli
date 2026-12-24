"use client"

import { useEffect, useRef, useState } from "react"
import { flushSync } from "react-dom"
import { PaperclipIcon } from "lucide-react"
import { MailAvatar } from "@/components/mail/avatar"
import { Lining } from "@/components/mail/lining"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { cn } from "@/lib/utils"

type Mail = { id: string; from: string; email: string; subject: string; text: string; time: string; mine?: boolean; file?: string; ours?: boolean }

const KARIM = "karim@studio-lumen.example"

/** Du plus récent au plus ancien, comme dans une boîte mail. `ours` : l'échange avec Karim. */
const MAILS: Mail[] = [
  { id: "5", from: "Karim Benali", email: KARIM, subject: "Re: Re: Devis vitrine", text: "Parfait, je lance l'impression demain matin.", time: "11:42", ours: true },
  { id: "a", from: "La Gazette du dehors", email: "bonjour@gazette-dehors.example", subject: "Trois balades sans voiture", text: "Le sac est prêt ? On part à la journée…", time: "11:30" },
  { id: "4", from: "moi", email: "", subject: "Re: Devis vitrine", text: "Validé ! Le bleu nuit, format A2.", time: "11:15", ours: true, mine: true },
  { id: "3", from: "Karim Benali", email: KARIM, subject: "Photos de l'atelier", text: "Deux essais de couleur. Tu préfères lequel ?", time: "10:58", ours: true, file: "essais.jpg" },
  { id: "b", from: "Relais Express", email: "notifications@relais-express.example", subject: "Ton colis est arrivé", text: "À retirer avant samedi avec ton code…", time: "10:20" },
  { id: "2", from: "moi", email: "", subject: "Re: Devis vitrine", text: "Je regarde ça ce matin.", time: "09:36", ours: true, mine: true },
  { id: "1", from: "Karim Benali", email: KARIM, subject: "Devis vitrine", text: "Bonjour Camille, voici le devis pour la vitrine.", time: "09:12", ours: true, file: "devis.pdf" },
]

type Mode = "mail" | "pli"
type Transition = { ready: Promise<unknown> }
type TypedStart = (options: { update: () => void; types: string[] }) => Transition

const motion = (id: string) => ({ viewTransitionName: `courrier-${id}`, viewTransitionClass: "courrier" }) as React.CSSProperties

export function Fold() {
  const [mode, setMode] = useState<Mode>("mail")
  const box = useRef<HTMLDivElement>(null)
  const touched = useRef(false)

  const change = (next: Mode) => {
    const apply = () => flushSync(() => setMode(next))
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    if (still || !("startViewTransition" in document)) return apply()
    try {
      const start = document.startViewTransition.bind(document) as unknown as TypedStart
      start({ update: apply, types: ["pli"] }).ready.catch(() => {})
    } catch {
      apply()
    }
  }
  const latest = useRef(change)
  latest.current = change

  // Le pli se fait une fois tout seul, quand on le regarde ; ensuite c'est le visiteur qui décide.
  useEffect(() => {
    if (!box.current) return
    let timer: ReturnType<typeof setTimeout> | undefined
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return
        observer.disconnect()
        timer = setTimeout(() => !touched.current && latest.current("pli"), 1400)
      },
      { threshold: 0.45 },
    )
    observer.observe(box.current)
    return () => {
      observer.disconnect()
      clearTimeout(timer)
    }
  }, [])

  return (
    <div ref={box}>
      <ToggleGroup
        type="single"
        value={mode}
        onValueChange={(value) => {
          touched.current = true
          if (value) change(value as Mode)
        }}
        aria-label="Comparer les deux présentations"
        spacing={1}
        className="mb-4 max-w-full rounded-full bg-signal-foreground/10 p-1"
      >
        {([["mail", "Une boîte mail"], ["pli", "La même, dans Pli"]] as const).map(([id, title]) => (
          <ToggleGroupItem key={id} value={id} className="h-11 rounded-full px-4 text-[0.9375rem] max-[22.5rem]:px-3 max-[22.5rem]:text-sm font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground data-[state=on]:bg-signal-foreground data-[state=on]:text-signal data-[state=on]:hover:bg-signal-foreground">
            {title}
          </ToggleGroupItem>
        ))}
      </ToggleGroup>
      <div className="@container h-[32rem] overflow-hidden rounded-3xl bg-background text-foreground shadow-2xl shadow-[oklch(0.35_0.09_80/0.35)]">
        {mode === "mail" ? <Rows /> : <Talk />}
      </div>
    </div>
  )
}

function Rows() {
  return (
    <ol className="flex h-full flex-col">
      {MAILS.map((m) => (
        <li key={m.id} className="min-h-0 flex-1 border-b last:border-0" style={m.ours ? motion(m.id) : undefined}>
          <div className={cn("flex h-full flex-col justify-center bg-background px-4 @2xl:flex-row @2xl:items-center @2xl:justify-start @2xl:gap-4 @2xl:px-6", m.mine && "text-muted-foreground")}>
            <p className="flex justify-between gap-3 text-[0.9375rem] font-semibold @2xl:w-52 @2xl:shrink-0">
              <span className="truncate">{m.from}</span><span className="text-xs font-normal text-muted-foreground tabular-nums @2xl:hidden">{m.time}</span>
            </p>
            <p className="min-w-0 truncate text-sm @2xl:flex-1 @2xl:text-[0.9375rem]"><span className="font-medium">{m.subject}</span> <span className="text-muted-foreground">: {m.text}</span></p>
            {m.file ? <PaperclipIcon aria-label="Pièce jointe" className="hidden size-4 text-muted-foreground @2xl:block" /> : null}
            <span className="hidden text-sm text-muted-foreground tabular-nums @2xl:block">{m.time}</span>
          </div>
        </li>
      ))}
    </ol>
  )
}

function Talk() {
  const others = MAILS.filter((m) => !m.ours)
  const ours = MAILS.filter((m) => m.ours).toReversed()
  const people = [{ from: "Karim Benali", email: KARIM, text: MAILS[0].text, time: MAILS[0].time }, ...others]
  return (
    <div className="flex h-full">
      <ul className="hidden w-72 shrink-0 border-r pt-3 @2xl:block">
        {people.map((p, i) => (
          <li key={p.email} className={cn("flex h-19 items-center gap-3 px-4", !i && "bg-accent")}>
            <MailAvatar kind={i ? "channel" : "person"} people={[{ name: p.from, email: p.email }]} className="size-11" />
            <div className="min-w-0 flex-1">
              <p className="flex items-baseline gap-2"><span className="flex-1 truncate text-[0.9375rem] font-semibold">{p.from}</span><span className="text-xs text-muted-foreground tabular-nums">{p.time}</span></p>
              <p className="truncate text-sm text-muted-foreground">{p.text}</p>
            </div>
          </li>
        ))}
      </ul>
      <div className="relative flex min-w-0 flex-1 flex-col bg-chat">
        <Lining seed={`p:${KARIM}`} />
        <div className="relative flex h-14 shrink-0 items-center gap-3 border-b bg-background px-4">
          <MailAvatar kind="person" people={[{ name: "Karim Benali", email: KARIM }]} className="size-9 text-sm" />
          <p className="font-semibold">Karim Benali</p>
        </div>
        <ol className="relative flex flex-1 flex-col justify-center gap-2 px-3 @2xl:px-6">
          {ours.map((m) => (
            <li key={m.id} style={motion(m.id)} className={cn("max-w-[85%] rounded-[1.125rem] px-3.5 py-2 text-[0.9375rem] leading-snug shadow-bubble @2xl:max-w-[75%]", m.mine ? "self-end rounded-br-[0.3rem] bg-mine text-mine-foreground" : "self-start rounded-bl-[0.3rem] bg-bubble text-bubble-foreground")}>
              {m.file ? <span className="mb-0.5 flex items-center gap-1.5 text-sm font-semibold"><PaperclipIcon aria-hidden className="size-3.5" /> {m.file}</span> : null}
              {m.text} <span className={cn("ml-1.5 text-[0.6875rem] tabular-nums", m.mine ? "text-mine-muted" : "text-muted-foreground")}>{m.time}</span>
            </li>
          ))}
        </ol>
      </div>
    </div>
  )
}
