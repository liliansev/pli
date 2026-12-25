import { ArchiveIcon, ArrowRightIcon, CalendarDaysIcon, HourglassIcon, ListFilterIcon, PaperclipIcon, ReplyIcon, SearchIcon, SendHorizontalIcon, SmileIcon, UndoIcon } from "lucide-react"
import { MailAvatar } from "@/components/mail/avatar"
import { Lining } from "@/components/mail/lining"
import { cn } from "@/lib/utils"

const KARIM = { name: "Karim Benali", email: "karim@studio-lumen.example" }
const LEA = { name: "Léa Marchand", email: "lea.marchand@courriel.example" }

const FILTERS = ["En attente de réponse", "Clients", "Plus d'un mois"]
const VIEWS = [["À répondre", ReplyIcon], ["Clients à relancer", HourglassIcon]] as const

/** Ce qu'on fait dans Pli, montré avec ses propres pièces : bulles, ligne qui glisse, recherche. */
export function Gestures() {
  return (
    <ul className="grid gap-4 md:grid-cols-2 lg:grid-cols-12 lg:gap-5">
      <Gesture name="Répondre" className="bg-chat lg:col-span-7" seed="chat" text="Tu écris, tu envoies. En face, la personne reçoit un e-mail normal, avec ta signature si tu veux.">
        <Bubble>On se voit jeudi pour la vitrine ?</Bubble>
        <Bubble mine>Oui, 14 h à l&apos;atelier.</Bubble>
        <div className="mt-2 flex items-center gap-3 rounded-full bg-background py-1.5 pr-1.5 pl-4 text-muted-foreground shadow-bubble">
          <PaperclipIcon className="size-4.5 shrink-0" /><span className="flex-1 truncate text-foreground">Je t&apos;apporte les essais</span><SmileIcon className="size-4.5 shrink-0" />
          <span className="grid size-9 shrink-0 place-items-center rounded-full bg-signal text-signal-foreground"><SendHorizontalIcon className="size-4.5" /></span>
        </div>
      </Gesture>

      <Gesture name="Annuler" dark className="lg:col-span-5" text="Tu as 5, 10 ou 30 secondes pour rattraper un envoi. Archiver, trier ou jeter s'annule aussi.">
        <Bubble mine>Bonjour Monsieur le Drecteur,</Bubble>
        <span className="flex items-center gap-2 self-end rounded-full bg-sidebar-accent-foreground px-4 py-2.5 text-[0.9375rem] font-semibold text-signal-foreground"><UndoIcon className="size-4" /> Annuler l&apos;envoi</span>
      </Gesture>

      <Gesture name="Trier" className="bg-secondary lg:col-span-5" text="Glisse une ligne vers la gauche pour archiver. Au clavier, E archive et L ouvre les libellés de Gmail. Une règle peut aussi ranger à ta place.">
        <div className="relative overflow-hidden rounded-2xl bg-primary text-primary-foreground">
          <span className="absolute inset-y-0 right-0 flex w-24 flex-col items-center justify-center gap-1 text-xs font-semibold"><ArchiveIcon className="size-5" /> Archiver</span>
          <div className="relative mr-24 flex items-center gap-3 rounded-r-2xl bg-background p-3 text-foreground">
            <MailAvatar kind="channel" people={[{ name: "Relais Express", email: "notifications@relais-express.example" }]} className="size-11" />
            <p className="min-w-0 flex-1"><span className="block truncate font-semibold">Relais Express</span><span className="block truncate text-sm text-muted-foreground">Ton colis est arrivé</span></p>
          </div>
        </div>
        <p className="mt-1 flex flex-wrap gap-2 text-sm font-semibold">
          {([["Clients", "bg-[oklch(0.62_0.17_258)]"], ["Famille", "bg-[oklch(0.75_0.14_0)]"], ["Factures", "bg-[oklch(0.65_0.15_155)]"]] as const).map(([label, dot]) => <span key={label} className="flex items-center gap-2 rounded-full bg-background px-3 py-1.5"><span className={cn("size-2.5 rounded-full", dot)} /> {label}</span>)}
        </p>
      </Gesture>

      <Gesture name="Réagir" className="bg-mine text-mine-foreground lg:col-span-7" seed="pli" ink="bg-[oklch(0.84_0.13_92/0.6)]" text="Un emoji suffit souvent. Si la personne est sur Gmail, il s'affiche sous son message. Sinon, elle le reçoit par e-mail.">
        <div className="flex items-end gap-3">
          <MailAvatar kind="person" people={[LEA]} className="size-11" />
          <div className="relative [&>p]:max-w-none">
            <Bubble>Le gîte est réservé, on part vendredi !</Bubble>
            <span className="absolute -bottom-5 left-4 rounded-full bg-background px-2.5 py-1 text-lg leading-none shadow-bubble">❤️</span>
          </div>
        </div>
        <span className="mt-6 flex w-fit gap-2.5 self-center rounded-full bg-background px-4 py-2 text-2xl leading-none shadow-bubble sm:gap-4"><span>👍</span><span className="rounded-full bg-accent ring-4 ring-accent">❤️</span><span>😂</span><span>😮</span><span>🎉</span></span>
      </Gesture>

      <Gesture name="Filtrer" dark className="md:col-span-2 lg:col-span-12 lg:flex-row-reverse lg:items-center lg:gap-14 lg:py-10" text="Non lus, pièce jointe, libellé, date, mots : les filtres se cumulent. Garde ceux qui servent souvent dans une vue, à portée de main à gauche. Elle se met à jour toute seule et ne change rien dans Gmail.">
        <div className="flex flex-col gap-5 sm:flex-row sm:items-center sm:gap-8">
          <p className="flex flex-wrap items-center gap-2 text-[0.9375rem] font-semibold sm:w-66 sm:shrink-0">
            <span className="grid h-9 w-12 place-items-center rounded-full bg-sidebar-accent"><ListFilterIcon className="size-4.5" /></span>
            {FILTERS.map((filter) => <span key={filter} className="rounded-full bg-sidebar-accent-foreground px-4 py-2 text-signal-foreground">{filter}</span>)}
          </p>
          <ArrowRightIcon className="size-7 shrink-0 text-sidebar-primary max-sm:ml-3 max-sm:rotate-90" />
          <div className="w-full font-semibold sm:w-60">
            <p className="px-3 text-sm">Vues</p>
            {VIEWS.map(([view, Icon], i) => <p key={view} className={cn("mt-1 flex items-center gap-3 rounded-xl px-3 py-2", i === 1 && "bg-sidebar-accent text-sidebar-accent-foreground")}><Icon className="size-4.5 shrink-0" /> {view}</p>)}
          </div>
        </div>
      </Gesture>

      <Gesture name="Chercher" className="bg-chat lg:col-span-7" seed="tarifs" text="Par nom, par mot, ou avec la recherche avancée de Gmail : from:marie has:attachment.">
        <div className="flex items-center gap-3 rounded-full bg-background px-4 py-3 shadow-bubble"><SearchIcon className="size-4.5 text-muted-foreground" /> devis</div>
        <div className="flex items-center gap-3 rounded-2xl bg-background p-3 shadow-bubble">
          <MailAvatar kind="person" people={[KARIM]} className="size-11" />
          <p className="min-w-0 flex-1"><span className="flex justify-between gap-3 font-semibold"><span className="truncate">Karim Benali</span><span className="text-xs font-normal text-muted-foreground">09:12</span></span><span className="block truncate text-sm text-muted-foreground">Voici le <mark className="rounded bg-mine px-0.5 text-mine-foreground">devis</mark> pour la vitrine.</span></p>
        </div>
      </Gesture>

      <Gesture name="S'absenter" className="bg-secondary lg:col-span-5" text="La réponse automatique et ses dates se règlent ici, tout comme ta signature.">
        <div className="rounded-2xl bg-background p-4">
          <p className="flex items-center justify-between gap-3 font-semibold">Réponse d&apos;absence <span className="flex h-6 w-10 justify-end rounded-full bg-primary p-0.5"><span className="size-5 rounded-full bg-background" /></span></p>
          <p className="mt-2 flex items-center gap-2 text-sm text-muted-foreground"><CalendarDaysIcon className="size-4" /> Du 24 décembre au 2 janvier</p>
        </div>
      </Gesture>
    </ul>
  )
}

function Gesture({ name, text, seed, ink, dark, className, children }: { name: string; text: string; /** Motif de doublure, s'il y en a un. */ seed?: string; ink?: string; dark?: boolean; className?: string; children: React.ReactNode }) {
  return (
    <li className={cn("relative isolate flex flex-col justify-between gap-8 overflow-hidden rounded-[1.75rem] p-5 sm:p-7", dark && "bg-sidebar text-sidebar-foreground", className)}>
      {seed ? <Lining seed={seed} className={cn("-z-10", ink)} /> : null}
      <div aria-hidden className="flex min-h-40 flex-col justify-center gap-2.5 select-none">{children}</div>
      <div>
        <h3 className={cn("font-display text-2xl font-extrabold tracking-tight", dark && "text-sidebar-accent-foreground")}>{name}</h3>
        <p className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">{text}</p>
      </div>
    </li>
  )
}

function Bubble({ mine, children }: { mine?: boolean; children: React.ReactNode }) {
  return <p className={cn("w-fit max-w-[88%] rounded-[1.25rem] px-4 py-2.5 shadow-bubble", mine ? "self-end rounded-br-[0.3rem] bg-mine text-mine-foreground" : "rounded-bl-[0.3rem] bg-bubble text-bubble-foreground")}>{children}</p>
}
