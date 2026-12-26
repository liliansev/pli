import { CircleIcon, ClockIcon, ListFilterIcon, PaperclipIcon, SearchIcon, SendHorizontalIcon, SmileIcon, UndoIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { glued } from "@/components/site/exchange"
import { cn } from "@/lib/utils"

const FILTERS = ["À répondre", "Pièce jointe", "7 derniers jours"]
const LATER = ["Demain matin", "Dans trois jours", "Lundi prochain"]

/** Ce qu'on fait dans Pli, montré avec ses propres pièces : bulles, envoi, pièces jointes. */
export function Gestures() {
  return (
    <>
      <ul className="grid gap-4 md:grid-cols-2 lg:grid-cols-3 lg:gap-5">
        <Gesture name="Répondre" className="bg-chat" seed="newsletters" text="Tu écris, tu envoies. En face, la personne reçoit un e-mail normal, avec ta signature si tu veux.">
          <Bubble>On se voit jeudi pour la vitrine&nbsp;?</Bubble>
          <Bubble mine>Oui, 14 h à l&apos;atelier.</Bubble>
          <div className="mt-2 flex items-center gap-3 rounded-full bg-background py-1.5 pr-1.5 pl-4 text-muted-foreground shadow-bubble">
            <PaperclipIcon className="size-4.5 shrink-0" /><span className="flex-1 truncate text-foreground">Je t&apos;apporte les essais</span><SmileIcon className="size-4.5 shrink-0" />
            <span className="grid size-9 shrink-0 place-items-center rounded-full bg-signal text-signal-foreground"><SendHorizontalIcon className="size-4.5" /></span>
          </div>
        </Gesture>

        <Gesture name="Annuler" dark text="Tu as 5, 10 ou 30 secondes pour rattraper un envoi. Archiver, trier ou jeter s'annule aussi.">
          <Bubble mine>Bonjour Monsieur le Drecteur,</Bubble>
          <span className="flex items-center gap-2 self-end rounded-full bg-sidebar-accent-foreground px-4 py-2.5 text-[0.9375rem] font-semibold text-signal-foreground"><UndoIcon className="size-4" /> Annuler l&apos;envoi</span>
        </Gesture>

        <Gesture name="Chercher et filtrer" className="bg-mine text-mine-foreground md:max-lg:col-span-2" text="La recherche avancée de Gmail, et des filtres qui se cumulent. Garde ceux qui servent souvent dans une vue.">
          <div className="rounded-2xl bg-background p-4 text-foreground shadow-bubble">
            <p className="flex items-center gap-2.5 rounded-full bg-secondary px-3.5 py-2"><SearchIcon className="size-4.5 text-muted-foreground" /> devis</p>
            <p className="mt-3 flex flex-wrap gap-2 font-medium">{FILTERS.map((filter, i) => <span key={filter} className={cn("rounded-full px-3.5 py-1.5", i < 2 ? "bg-primary text-primary-foreground" : "bg-secondary")}>{filter}</span>)}</p>
          </div>
          <span className="flex items-center gap-2 self-end rounded-full bg-mine-foreground px-4 py-2.5 text-[0.9375rem] font-semibold text-mine"><ListFilterIcon className="size-4" /> Créer une vue</span>
        </Gesture>
      </ul>

      <p className="mt-10 max-w-[64ch] text-[1.0625rem] text-pretty">Et aussi&nbsp;: des règles qui classent les prochains messages d&apos;un expéditeur même quand Pli est fermé, le gras, les listes et les liens dans tes messages, les réactions emoji, ta signature, la réponse d&apos;absence, et une touche par geste si tu préfères le clavier.</p>
    </>
  )
}

/** Ce qui n'est pas pour maintenant : une ligne à cocher, ou un retour plus tard. */
export function TodoAndLater() {
  return (
    <ul className="grid gap-4 md:grid-cols-2 lg:grid-cols-1 lg:gap-5">
      <Gesture name="À faire" dark text="Ce qu'on te demande devient une ligne à cocher, et l'e-mail part dans les archives. Un clic t'y ramène. Une option, encore à l'essai, recopie la liste dans Rappels, l'app d'Apple.">
        <Bubble>Tu peux m&apos;envoyer la facture&nbsp;?</Bubble>
        <p className="flex items-center gap-3.5 rounded-2xl bg-sidebar-accent px-4 py-3.5 text-sidebar-accent-foreground">
          <CircleIcon className="size-6 shrink-0" />
          <span className="min-w-0"><span className="block font-semibold">Envoyer la facture</span><span className="block text-sm text-sidebar-foreground">Karim Benali</span></span>
        </p>
      </Gesture>
      <Gesture name="Pas maintenant" className="bg-chat" seed="prix" text="La discussion part et revient au bon moment. Ton Mac te prévient, même si Pli est fermé. Après un envoi, elle ne revient que si personne n'a répondu.">
        <div className="rounded-2xl bg-background p-2 font-medium shadow-bubble">
          {LATER.map((moment, i) => <p key={moment} className={cn("flex items-center gap-3 rounded-xl px-3.5 py-2.5", !i && "bg-secondary")}><ClockIcon className="size-4.5 text-muted-foreground" /> {moment}</p>)}
          <p className="flex items-center justify-between gap-3 px-3.5 py-2.5">Seulement si personne ne répond <span className="flex h-6 w-10 shrink-0 justify-end rounded-full bg-primary p-0.5"><span className="size-5 rounded-full bg-background" /></span></p>
        </div>
      </Gesture>
    </ul>
  )
}

function Gesture({ name, text, seed, dark, className, children }: { name: string; text: string; /** Motif de doublure, s'il y en a un. */ seed?: string; dark?: boolean; className?: string; children: React.ReactNode }) {
  return (
    <li className={cn("relative isolate flex flex-col justify-between gap-8 overflow-hidden rounded-[1.75rem] p-5 sm:p-7", dark && "bg-sidebar text-sidebar-foreground", className)}>
      {seed ? <Lining seed={seed} className="-z-10" /> : null}
      <div aria-hidden className="flex min-h-40 flex-1 flex-col justify-center gap-2.5 select-none">{children}</div>
      <div>
        <h3 className={cn("font-display text-2xl font-extrabold tracking-tight", dark && "text-sidebar-accent-foreground")}>{name}</h3>
        <p className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">{glued(text)}</p>
      </div>
    </li>
  )
}

function Bubble({ mine, children }: { mine?: boolean; children: React.ReactNode }) {
  return <p className={cn("w-fit max-w-[88%] rounded-[1.25rem] px-4 py-2.5 shadow-bubble", mine ? "self-end bg-mine text-mine-foreground" : "bg-bubble text-bubble-foreground")}>{children}</p>
}
