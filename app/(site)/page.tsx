import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"
import { ArrowRightIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { Answers } from "@/components/site/answers"
import { DemoButton } from "@/components/site/demo-button"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { OfferSheet } from "@/components/site/offer-sheet"
import { Question } from "@/components/site/question"
import { TryDemo } from "@/components/site/try-demo"
import { Button } from "@/components/ui/button"
import { OFFERS_SUMMARY } from "@/lib/offers"
import { GUIDE_URL, MAC_CODE_URL, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import mac from "@/public/apercu-mac.webp"
import desk from "@/public/apercu-ordinateur.webp"
import phone from "@/public/apercu-telephone.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Gmail, comme une messagerie`,
  description: `${SITE_NAME} affiche ta boîte Gmail comme une messagerie : tu ouvres une personne, et tous vos échanges s'enchaînent en bulles. Gratuit à installer, démo sans compte.`,
  alternates: { canonical: "/" },
}

const GESTURES: [string, string][] = [
  ["Répondre", "Tu écris, tu envoies. En face, la personne reçoit un e-mail normal, avec ta signature si tu veux."],
  ["Se raviser", "Un envoi se rattrape pendant 5, 10 ou 30 secondes. Une archive, un tri ou une mise à la corbeille aussi."],
  ["Trier", "Au pouce, tu glisses pour archiver. Au clavier, E archive et L ouvre les libellés. Ce sont ceux de Gmail, avec tes filtres."],
  ["Réagir", "Un emoji suffit souvent. Si la personne est sur Gmail, il s'affiche sous son message. Sinon, elle le reçoit par e-mail."],
  ["Retrouver", "Un nom, un mot, ou la recherche avancée de Gmail : from:marie has:attachment."],
  ["S'absenter", "La réponse automatique et ses dates se règlent ici, tout comme ta signature."],
]

const ROUTE: [string, string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli ne les déplace pas."],
  ["Le serveur de Pli", "Il les met en forme au passage. Il n'a pas de base de données : rien n'y est enregistré."],
  ["Ton navigateur", "Il garde une copie de ce que tu as ouvert, pour aller vite. Elle s'efface quand tu te déconnectes."],
]

const MAC: [string, string][] = [
  ["Sans intermédiaire", "Elle parle à Gmail directement, sans passer par un serveur de Pli."],
  ["L'accès dans le Trousseau", "L'autorisation donnée par Google est rangée là où ton Mac garde déjà tes mots de passe."],
  ["À sa place sur le Mac", "Notifications, raccourcis clavier, et une fenêtre à part pour écrire ou lire un message."],
]

const MAC_LIMITS = [
  "Il faut macOS 14 ou plus récent.",
  "Elle marche avec la boîte de démonstration. Les essais avec un vrai compte Gmail viennent de commencer.",
  "Pas encore de téléchargement : pour l'ouvrir, il faut l'assembler soi-même avec Xcode.",
]

const ANSWERS: [string, React.ReactNode][] = [
  ["Je peux connecter ma boîte dès maintenant ?", <>Oui, si tu installes Pli chez toi : c&apos;est gratuit, et connecter Gmail prend une dizaine de minutes avec <a href={GUIDE_URL}>le guide</a>. Pour une version sans installation, il faut attendre que Google valide l&apos;application.</>],
  ["Mes correspondants voient une différence ?", "Non. Ils reçoivent un e-mail envoyé depuis ton adresse Gmail, dans le même fil que d'habitude. Seule nuance : hors de Gmail, une réaction emoji arrive comme un petit e-mail."],
  ["Et si j'arrête ?", "Tu rouvres Gmail et tout est là : messages, libellés, brouillons. Tu peux retirer l'accès de Pli depuis ton compte Google."],
  ["Il manque quoi ?", "La mise en attente et l'envoi programmé : Google ne les ouvre à aucune autre application. Et une seule boîte à la fois pour l'instant."],
  ["Ça marche sur mon téléphone ?", "Oui, dans le navigateur, et tu peux l'ajouter à l'écran d'accueil. Il n'y a pas d'app à télécharger dans un store."],
  ["Et avec une autre adresse que Gmail ?", "Non. Pli ne lit que Gmail, y compris les adresses d'entreprise sous Google Workspace."],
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
            <div>
              <div className="flex flex-col gap-2.5 sm:flex-row">
                <DemoButton className="h-13 rounded-2xl bg-signal-foreground px-6 text-base font-semibold text-signal hover:bg-signal-foreground/90" />
                <Button asChild variant="outline" className="h-13 rounded-2xl border-signal-foreground/70 bg-transparent px-6 text-base font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground dark:border-signal-foreground/70 dark:bg-transparent dark:hover:bg-signal-foreground/10">
                  <Link href="/tarifs">Voir les tarifs</Link>
                </Button>
              </div>
              <p className="mt-3 text-[0.9375rem] font-medium max-sm:text-center">La démo s&apos;ouvre sans compte.</p>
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
            <figure className="mt-8 md:mt-12 xl:-mx-16">
              <div className="flex flex-col items-center gap-6 md:flex-row md:items-stretch md:gap-[2.5%]">
                <Image src={desk} sizes="(min-width: 1280px) 960px, (min-width: 768px) 74vw, 100vw" alt="Pli sur ordinateur : les dossiers, la liste des personnes et la discussion avec Karim, ouverte en bulles." className="min-w-0 rounded-xl shadow-2xl shadow-[oklch(0.3_0.06_264/0.25)] md:flex-[1.6] md:rounded-2xl" />
                <Image src={phone} sizes="(min-width: 768px) 24vw, 72vw" alt="La même discussion sur téléphone, en plein écran et en sombre." className="w-[72%] max-w-72 min-w-0 rounded-[2rem] shadow-2xl shadow-[oklch(0.3_0.06_264/0.4)] max-md:-order-1 md:w-auto md:max-w-none md:flex-[0.46] md:rounded-[clamp(1rem,2.4vw,2rem)]" />
              </div>
              <figcaption className="mt-5 text-[0.9375rem] text-muted-foreground max-md:text-center">La boîte de démonstration, ouverte dans un navigateur : en clair sur ordinateur, en sombre sur téléphone.</figcaption>
            </figure>
          </section>

          <section aria-labelledby="gestes" className="pb-[var(--spacing-section)]">
            <Question id="gestes" lines={["Je peux tout faire", "sans rouvrir Gmail ?"]} />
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

          <section aria-labelledby="mac" className="pb-[var(--spacing-section)]">
            <Question id="mac" lines={["Et sur mon Mac ?"]} />
            <figure className="mt-8 md:mt-12 xl:-mx-16">
              <Image src={mac} sizes="(min-width: 1280px) 1216px, (min-width: 768px) 100vw, 175vw" alt="L'app Mac de Pli, ouverte sur la discussion avec Léa. La moitié gauche est en clair, la moitié droite en sombre." className="aspect-[23/25] w-full rounded-xl object-cover object-right shadow-2xl shadow-[oklch(0.3_0.06_264/0.3)] md:aspect-[8/5] md:rounded-2xl" />
              <figcaption className="mt-5 text-[0.9375rem] text-muted-foreground max-md:text-center">L&apos;app Mac avec la boîte de démonstration. Elle suit l&apos;apparence de ton Mac, claire ou sombre.</figcaption>
            </figure>
            <div className="mt-8 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-10 lg:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)] lg:gap-8">
              <div className="rounded-[1.75rem] rounded-bl-md bg-bubble px-6 py-7 shadow-bubble md:px-10 md:py-9">
                <p className="font-display text-2xl leading-snug font-bold tracking-tight text-balance">Une vraie app arrive : <br className="max-sm:hidden" />le même Pli, écrit pour le Mac.</p>
                <dl className="mt-5 flex flex-col gap-4">
                  {MAC.map(([name, text]) => (
                    <div key={name}>
                      <dt className="text-[1.0625rem] font-bold">{name}</dt>
                      <dd className="max-w-[54ch] text-[1.0625rem] text-pretty text-muted-foreground">{text}</dd>
                    </div>
                  ))}
                </dl>
              </div>
              <div className="rounded-[1.75rem] border-2 border-dashed border-primary/45 bg-chat px-6 py-7 md:px-8">
                <h3 className="text-[1.0625rem] font-bold">C&apos;est une première version, gratuite</h3>
                <ul className="mt-3 flex list-disc flex-col gap-2 pl-5 text-[1.0625rem] text-pretty marker:text-primary/60">
                  {MAC_LIMITS.map((limit) => <li key={limit}>{limit}</li>)}
                </ul>
                <Button asChild variant="outline" className="mt-6 h-12 rounded-xl px-6 text-base font-semibold max-sm:w-full max-sm:px-3"><a href={MAC_CODE_URL}>Voir le code de l&apos;app Mac</a></Button>
              </div>
            </div>
          </section>
        </div>
      </div>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/70" />
        <div className="relative mx-auto max-w-6xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Question id="donnees" lines={["Et mes e-mails,", "qui les lit ?"]} />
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
          <p className="mt-10 max-w-[58ch] text-[1.0625rem] text-pretty">L&apos;app Mac saute l&apos;étape du milieu : elle va chercher tes messages chez Gmail, et sa copie reste sur ton Mac.</p>
          <p className="mt-4 max-w-[58ch] text-[1.0625rem] text-pretty">
            Pas de publicité, pas de mesure d&apos;audience, pas d&apos;intelligence artificielle qui passe derrière toi. Le code est public, <a href={REPO_URL} className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">va vérifier</a>, ou lis la <Link href="/confidentialite" className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">page confidentialité</Link>.
          </p>
        </div>
      </section>

      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-6xl edge-5 md:edge-8">
          <section aria-labelledby="tarifs" className="py-[var(--spacing-section)]">
            <Question id="tarifs" lines={["Combien ça coûte ?"]} />
            <p className="mt-8 w-fit max-w-[46ch] rounded-[1.375rem] rounded-bl-[0.3rem] bg-bubble px-5 py-3.5 text-[1.0625rem] font-medium text-pretty shadow-bubble md:mt-12">{OFFERS_SUMMARY}</p>
            <div className="mt-4"><OfferSheet /></div>
            <Link href="/tarifs" className="group mt-5 flex min-h-11 w-fit items-center gap-2 rounded-lg text-[1.0625rem] font-bold underline decoration-2 underline-offset-4">Comparer les offres ligne par ligne <ArrowRightIcon aria-hidden className="size-5 shrink-0 transition-transform group-hover:translate-x-1" /></Link>
          </section>

          <Answers title="Autres questions" items={ANSWERS} />
        </div>
      </div>

      <TryDemo />
    </main>
  )
}
