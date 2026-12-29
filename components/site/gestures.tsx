import Image from "next/image"
import { ListFilterIcon, SearchIcon, UndoIcon } from "lucide-react"
import { glued } from "@/components/site/exchange"
import { cn } from "@/lib/utils"
import card from "@/public/mac/tache.webp"

const FILTERS = ["À répondre", "Pièce jointe", "7 derniers jours"]
const TASK = [
  ["Le titre s'écrit tout seul", "Pli part de la demande et lit la date quand il y en a une. Tu corriges si besoin."],
  ["Et l'e-mail remonte", "Il revient en tête d'Inbox à l'heure dite. Si Pli est fermé, ton Mac te prévient quand même, et l'e-mail revient à l'ouverture."],
]

/** Ce qu'on fait dans Pli, montré avec ses propres pièces : bulles, envoi, pièces jointes. */
export function Gestures() {
  return (
    <>
      <ul className="grid gap-4 md:grid-cols-2 lg:gap-5">
        <Gesture name="Annuler" dark text="Tu as quelques secondes pour rattraper un envoi, et ton texte revient. Archiver, trier ou jeter s'annule aussi.">
          <Bubble mine>Bonjour Monsieur le Drecteur,</Bubble>
          <span className="flex items-center gap-2 self-end rounded-full bg-sidebar-accent-foreground px-4 py-2.5 text-[0.9375rem] font-semibold text-signal-foreground"><UndoIcon className="size-4" /> Annuler l&apos;envoi</span>
        </Gesture>

        <Gesture name="Chercher et filtrer" className="bg-mine text-mine-foreground" text="La recherche avancée de Gmail, et des filtres qui se cumulent. Garde ceux qui servent souvent dans une vue.">
          <div className="rounded-2xl bg-background p-4 text-foreground shadow-bubble">
            <p className="flex items-center gap-2.5 rounded-full bg-secondary px-3.5 py-2"><SearchIcon className="size-4.5 text-muted-foreground" /> devis</p>
            <p className="mt-3 flex flex-wrap gap-2 font-medium">{FILTERS.map((filter, i) => <span key={filter} className={cn("rounded-full px-3.5 py-1.5", i < 2 ? "bg-primary text-primary-foreground" : "bg-secondary")}>{filter}</span>)}</p>
          </div>
          <span className="flex items-center gap-2 self-end rounded-full bg-mine-foreground px-4 py-2.5 text-[0.9375rem] font-semibold text-mine"><ListFilterIcon className="size-4" /> Créer une vue</span>
        </Gesture>
      </ul>

      <p className="mt-10 max-w-[64ch] text-[1.0625rem] text-pretty">Et aussi&nbsp;: des règles qui classent les prochains messages d&apos;un expéditeur même quand Pli est fermé, le gras, les listes et les liens dans tes messages, les réactions emoji, ta signature, la réponse d&apos;absence, une réponse qui part toujours de l&apos;adresse où on t&apos;a écrit, et une touche par geste si tu préfères le clavier.</p>
    </>
  )
}

/** Un e-mail devient une tâche : la demande, puis la vraie carte de l'app. */
export function NewTask() {
  return (
    <div className="flex flex-col justify-between gap-8 rounded-[1.75rem] bg-mine p-5 text-mine-foreground sm:p-7">
      <div className="flex flex-1 flex-col justify-center gap-2.5">
        <Bubble>Je te laisse m&apos;envoyer la facture du solde&nbsp;?</Bubble>
        <Image src={card} alt="La carte « À faire » de l'app : le titre « Envoyer la facture du solde » est déjà écrit, le jour choisi est lundi, avec deux boutons, « Enregistrer » et « Enregistrer et archiver »." sizes="(min-width: 1280px) 440px, (min-width: 1024px) 34vw, 90vw" className="h-auto w-full rounded-[4.4%/8.7%] shadow-xl shadow-[oklch(0.2_0_0/0.25)]" />
      </div>
      <dl className="grid gap-5 sm:max-lg:grid-cols-2">
        {TASK.map(([name, text]) => <div key={name}><dt className="font-display text-2xl font-extrabold tracking-tight">{name}</dt><dd className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">{glued(text)}</dd></div>)}
      </dl>
    </div>
  )
}

function Gesture({ name, text, dark, className, children }: { name: string; text: string; dark?: boolean; className?: string; children: React.ReactNode }) {
  return (
    <li className={cn("flex flex-col justify-between gap-8 rounded-[1.75rem] p-5 sm:p-7", dark && "bg-sidebar text-sidebar-foreground", className)}>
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
