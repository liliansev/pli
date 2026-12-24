import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"
import { CheckIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { DemoButton } from "@/components/site/demo-button"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Question } from "@/components/site/question"
import { Button } from "@/components/ui/button"
import { OFFERS, type Offer } from "@/lib/offers"
import { REPO_URL, SITE_DESCRIPTION, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import desk from "@/public/apercu-ordinateur.webp"
import phone from "@/public/apercu-telephone.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Gmail, comme une messagerie`,
  description: `${SITE_DESCRIPTION} Tu ouvres une personne, pas un fil. Logiciel libre, sans base de données.`,
}

const GESTURES: [string, string][] = [
  ["Répondre", "Tu écris, tu envoies. En face, la personne reçoit un e-mail normal, avec ta signature si tu veux."],
  ["Se raviser", "Un envoi se rattrape pendant 5, 10 ou 30 secondes. Une archive, un tri ou une mise à la corbeille aussi."],
  ["Trier", "Au pouce, tu glisses pour archiver. Au clavier, E archive et L ouvre les libellés. Ce sont ceux de Gmail, avec tes filtres."],
  ["Réagir", "Un emoji suffit souvent. Si la personne est sur Gmail, il s'affiche sous son message. Sinon, elle le reçoit par e-mail."],
  ["Retrouver", "Un nom, un mot, ou la recherche avancée de Gmail : from:marie has:attachment."],
  ["S'absenter", "La réponse automatique et ses dates se règlent ici, tout comme ta signature."],
]

const ROUTE: [string, string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli ne les déplace pas."],
  ["Le serveur de Pli", "Il les met en forme au passage. Il n'a pas de base de données : rien n'y est enregistré."],
  ["Ton navigateur", "Il garde une copie de ce que tu as ouvert, pour aller vite. Elle s'efface quand tu te déconnectes."],
]

const ANSWERS: [string, string][] = [
  ["Mes correspondants voient une différence ?", "Non. Ils reçoivent un e-mail envoyé depuis ton adresse Gmail, dans le même fil que d'habitude. Seule nuance : hors de Gmail, une réaction emoji arrive comme un petit e-mail."],
  ["Et si j'arrête ?", "Tu rouvres Gmail et tout est là : messages, libellés, brouillons. Tu peux retirer l'accès de Pli depuis ton compte Google."],
  ["Il manque quoi ?", "La mise en attente et l'envoi programmé : Google ne les ouvre à aucune autre application. Et une seule boîte à la fois pour l'instant."],
  ["Ça marche sur mon téléphone ?", "Oui, dans le navigateur, et tu peux l'ajouter à l'écran d'accueil. Il n'y a pas d'app à télécharger dans un store."],
  ["Pourquoi le code est public ?", "Parce qu'une app qui lit tes e-mails doit pouvoir être vérifiée. Tu peux aussi la faire tourner toi-même, gratuitement."],
]

export default function Home() {
  return (
    <main id="contenu">
      <div className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
        <SiteHeader />
        <div className="relative mx-auto max-w-6xl edge-5 pt-10 pb-[var(--spacing-section)] md:edge-8 md:pt-12">
          <h1 className="font-display text-[length:var(--text-hero)] leading-[0.98] font-extrabold tracking-[-0.035em] text-balance">Ouvre une personne, <br className="max-md:hidden" />pas un fil.</h1>
          <div className="mt-6 flex flex-col gap-6 md:mt-8 md:flex-row md:items-end md:justify-between">
            <p className="max-w-[40ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty">
              {SITE_NAME} affiche ta boîte Gmail comme une messagerie. Tous les échanges avec quelqu&apos;un, au même endroit, en bulles.
            </p>
            <div className="flex flex-col gap-2.5 sm:flex-row">
              <DemoButton className="h-13 rounded-2xl bg-signal-foreground px-6 text-base font-semibold text-signal hover:bg-signal-foreground/90" />
              <Button asChild variant="outline" className="h-13 rounded-2xl border-signal-foreground/70 bg-transparent px-6 text-base font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground dark:border-signal-foreground/70 dark:bg-transparent dark:hover:bg-signal-foreground/10">
                <a href="#tarifs">Voir les offres</a>
              </Button>
            </div>
          </div>
          <div className="mt-10 md:mt-12"><Fold /></div>
        </div>
      </div>

      <div className="relative bg-chat">
        <Lining seed="chat" />
        <div className="relative mx-auto max-w-6xl edge-5 md:edge-8">
          <section className="py-[var(--spacing-section)]">
            <Question lines={["Montre-moi en vrai."]} />
            <div className="relative mt-8 md:mt-12 md:pb-16">
              <Image src={desk} sizes="(min-width: 1152px) 1024px, 100vw" alt="Pli sur ordinateur : les dossiers, la liste des personnes et une discussion ouverte en bulles." className="w-full rounded-xl shadow-2xl shadow-[oklch(0.3_0.06_264/0.25)] md:w-[92%] md:rounded-2xl" />
              <Image src={phone} sizes="(min-width: 768px) 260px, 60vw" alt="La même discussion sur téléphone, en plein écran." className="ml-auto w-[58%] rounded-[2rem] border-4 border-signal-foreground shadow-2xl shadow-[oklch(0.3_0.06_264/0.4)] max-md:relative max-md:-mt-10 md:absolute md:right-0 md:bottom-0 md:w-[clamp(10rem,26%,15rem)]" />
            </div>
          </section>

          <section aria-labelledby="gestes" className="pb-[var(--spacing-section)]">
            <Question id="gestes" lines={["Je peux tout faire", "sans rouvrir Gmail ?"]} />
            <div className="mt-8 max-w-4xl rounded-[1.75rem] rounded-bl-md bg-bubble px-6 py-4 shadow-bubble md:mt-12 md:px-10 md:py-6">
              <dl>
                {GESTURES.map(([verb, text]) => (
                  <div key={verb} className="grid gap-1 border-b py-5 last:border-0 md:grid-cols-[13rem_minmax(0,1fr)] md:items-baseline md:gap-8 md:py-6">
                    <dt className="font-display text-2xl font-bold tracking-tight">{verb}</dt>
                    <dd className="max-w-[58ch] text-[1.0625rem] text-pretty text-muted-foreground">{text}</dd>
                  </div>
                ))}
              </dl>
            </div>
          </section>
        </div>
      </div>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/70" />
        <div className="relative mx-auto max-w-6xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Question id="donnees" lines={["Et mes e-mails,", "qui les lit ?"]} />
          <p className="mt-10 max-w-[20ch] font-display text-[length:var(--text-question)] leading-tight font-bold tracking-tight text-balance text-sidebar-accent-foreground md:mt-14">Toi. Voici leur trajet, en entier.</p>
          <ol className="mt-8 grid gap-8 md:mt-10 md:grid-cols-3 md:gap-0">
            {ROUTE.map(([place, text], i) => (
              <li key={place} className="relative pl-9 md:pt-9 md:pr-10 md:pl-0">
                <span aria-hidden className={cn("absolute top-2 left-0 size-4 rounded-full border-3 border-sidebar-primary md:top-0", i === 1 ? "bg-sidebar" : "bg-sidebar-primary")} />
                {i < 2 ? <span aria-hidden className="absolute top-7 bottom-[-2rem] left-[7px] w-0.5 bg-sidebar-primary/50 md:top-[7px] md:right-1 md:bottom-auto md:left-5 md:h-0.5 md:w-auto" /> : null}
                <h3 className="text-lg font-bold text-sidebar-accent-foreground">{place}</h3>
                <p className="mt-1.5 max-w-[34ch] text-[1.0625rem] text-pretty">{text}</p>
              </li>
            ))}
          </ol>
          <p className="mt-10 max-w-[58ch] text-[1.0625rem] text-pretty">
            Pas de publicité, pas de mesure d&apos;audience, pas d&apos;intelligence artificielle qui passe derrière toi. Le code est public, <a href={REPO_URL} className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">va vérifier</a>, ou lis la <Link href="/confidentialite" className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">page confidentialité</Link>.
          </p>
        </div>
      </section>

      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-6xl edge-5 md:edge-8">
          <section aria-labelledby="tarifs" className="py-[var(--spacing-section)]">
            <Question id="tarifs" lines={["Combien ça coûte ?"]} />
            <ul className="mt-8 flex flex-col gap-4 md:mt-12">
              {OFFERS.map((offer) => <OfferRow key={offer.id} offer={offer} />)}
            </ul>
          </section>

          <section aria-label="Autres questions" className="mx-auto flex max-w-3xl flex-col gap-3 pb-[var(--spacing-section)]">
            {ANSWERS.map(([question, answer]) => (
              <details key={question} className="group flex flex-col">
                <summary className="ml-auto flex min-h-12 w-fit max-w-[90%] list-none items-center gap-3 rounded-[1.375rem] rounded-br-[0.3rem] bg-mine px-5 py-2.5 text-[1.0625rem] font-semibold text-mine-foreground shadow-bubble [&::-webkit-details-marker]:hidden">
                  {question}
                  <span aria-hidden className="relative size-3.5 shrink-0 before:absolute before:inset-x-0 before:top-1/2 before:h-0.5 before:-translate-y-1/2 before:bg-current after:absolute after:inset-y-0 after:left-1/2 after:w-0.5 after:-translate-x-1/2 after:bg-current after:transition-transform group-open:after:scale-y-0" />
                </summary>
                <p className="mt-2 mb-3 w-fit max-w-[90%] rounded-[1.375rem] rounded-bl-[0.3rem] bg-bubble px-5 py-3.5 text-[1.0625rem] text-pretty text-bubble-foreground shadow-bubble md:max-w-[80%]">{answer}</p>
              </details>
            ))}
          </section>
        </div>
      </div>

      <section className="relative overflow-hidden bg-signal text-signal-foreground">
        <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
        <div className="relative mx-auto flex max-w-6xl flex-col items-start gap-8 edge-5 py-[var(--spacing-section)] md:flex-row md:items-end md:justify-between md:edge-8">
          <div>
            <h2 className="max-w-[16ch] font-display text-[length:var(--text-hero)] leading-none font-extrabold tracking-[-0.035em] text-balance">Essaie avant de connecter.</h2>
            <p className="mt-5 max-w-[44ch] text-[length:var(--text-lead)] font-medium text-pretty">La démo ouvre la boîte d&apos;une personne inventée. Tout y marche, et rien ne part sur Internet.</p>
          </div>
          <DemoButton className="h-13 shrink-0 rounded-2xl bg-signal-foreground px-7 text-base font-semibold text-signal hover:bg-signal-foreground/90" />
        </div>
      </section>
    </main>
  )
}

const STAMPS: Record<Offer["id"], string> = {
  libre: "bg-secondary text-secondary-foreground [--ink:var(--lining)]",
  heberge: "bg-signal text-signal-foreground [--ink:oklch(0.74_0.16_84/0.55)]",
  equipe: "bg-sidebar text-sidebar-primary [--ink:var(--sidebar-accent)]",
}

function OfferRow({ offer }: { offer: Offer }) {
  return (
    <li className="grid gap-6 rounded-[1.75rem] bg-bubble p-6 shadow-bubble md:grid-cols-[12.5rem_minmax(0,1fr)] md:gap-x-10 md:p-8 lg:grid-cols-[12.5rem_minmax(0,1fr)_auto] lg:items-center">
      <div className={cn("stamp relative w-44 md:w-full", STAMPS[offer.id])}>
        <Lining seed={offer.id} className="bg-(--ink)" />
        <div className="relative flex aspect-[5/4] flex-col justify-between p-2">
          <h3 className="text-base font-bold">{offer.name}</h3>
          <p><span className="block font-display text-[2.75rem] leading-none font-extrabold tracking-tight tabular-nums">{offer.price}</span><span className="mt-1.5 block text-sm font-semibold">{offer.unit}</span></p>
        </div>
      </div>
      <div>
        <p className="max-w-[46ch] text-lg leading-snug font-semibold text-pretty">{offer.pitch}</p>
        <ul className="mt-4 flex flex-col gap-2">
          {offer.points.map((point) => <li key={point} className="flex gap-2.5 text-pretty"><CheckIcon aria-hidden className="mt-1 size-4 shrink-0 text-primary" /> {point}</li>)}
        </ul>
        <p className="mt-4 text-sm text-muted-foreground">{offer.note}</p>
      </div>
      <div className="flex flex-col gap-2 md:col-start-2 md:w-56 lg:col-start-auto lg:w-48">
        <Button asChild variant={offer.id === "heberge" ? "outline" : "default"} className="h-12 rounded-xl text-base font-semibold"><a href={offer.action.href}>{offer.action.label}</a></Button>
        {offer.status ? <p className="text-sm text-pretty text-muted-foreground">{offer.status}</p> : null}
      </div>
    </li>
  )
}
