import type { Metadata } from "next"
import Image, { getImageProps, type StaticImageData } from "next/image"
import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"
import { Answers } from "@/components/site/answers"
import { Exchange, glued } from "@/components/site/exchange"
import { Film, type Shot } from "@/components/site/film"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Gestures, TodoAndLater } from "@/components/site/gestures"
import { Offer } from "@/components/site/offer"
import { Sprint } from "@/components/site/sprint"
import { Taste } from "@/components/site/taste"
import { TryDemo } from "@/components/site/try-demo"
import { Waiting } from "@/components/site/waiting"
import { BUY_URL, FIXES, PRICE, REFUND } from "@/lib/offer"
import { REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import contacts from "@/public/mac/contacts.webp"
import contactsSmall from "@/public/mac/contacts-petit.webp"
import openingStart from "@/public/mac/film/ouverture-debut.webp"
import openingEnd from "@/public/mac/film/ouverture-fin.webp"
import openingSmallStart from "@/public/mac/film/ouverture-petit-debut.webp"
import openingSmallEnd from "@/public/mac/film/ouverture-petit-fin.webp"
import sortingStart from "@/public/mac/film/tri-debut.webp"
import sortingEnd from "@/public/mac/film/tri-fin.webp"
import sortingSmallStart from "@/public/mac/film/tri-petit-debut.webp"
import sortingSmallEnd from "@/public/mac/film/tri-petit-fin.webp"
import fresh from "@/public/mac/neuf.webp"
import batch from "@/public/mac/newsletters.webp"
import news from "@/public/mac/notifications.webp"
import records from "@/public/mac/records.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Traite tes e-mails Gmail plus vite, et avec plaisir`,
  description: "Une app Mac pour Gmail : chaque personne a sa discussion, en bulles. Un geste, et tu passes à la suivante. Un seul paiement, sans abonnement. Démo sans compte.",
  alternates: { canonical: "/" },
}

const OPENING: { large: Shot; small: Shot } = {
  large: { video: "/mac/film/ouverture.mp4", start: openingStart, end: openingEnd },
  small: { video: "/mac/film/ouverture-petit.mp4", start: openingSmallStart, end: openingSmallEnd },
}

const SORTING: { large: Shot; small: Shot } = {
  large: { video: "/mac/film/tri.mp4", start: sortingStart, end: sortingEnd },
  small: { video: "/mac/film/tri-petit.mp4", start: sortingSmallStart, end: sortingSmallEnd },
}

const ROUTE: [string, string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli les lit là où ils sont."],
  ["Ton Mac", "Il garde une copie des derniers mois, pour s'ouvrir vite et sans réseau. L'accès à Gmail est rangé dans le Trousseau. Quand tu te déconnectes, les deux sont effacés."],
]

const GUARDS: [string, string][] = [
  ["Pas de mouchard", "Les images cachées qui préviennent l'expéditeur quand tu ouvres son e-mail ne se chargent pas."],
  ["Pas de faux lien", "Un lien qui affiche une adresse et en ouvre une autre te demande confirmation."],
  ["Pas de fausse réponse", "Si ta réponse doit partir ailleurs qu'à l'expéditeur affiché, Pli te le dit avant l'envoi."],
]

const CONTACTS: [string, string][] = [
  ["Tous vos sujets", "Reçus, envoyés, archivés ou à plusieurs, dans une seule discussion. Chacun garde sa couleur."],
  ["Le bon fichier", "Cherche par nom, sépare documents et photos, ou remonte au message d'où il vient."],
  ["Sans les logos", "Une image de signature n'est pas une photo. Pli la met de côté."],
]

const ANSWERS: [string, React.ReactNode][] = [
  BUY_URL
    ? ["Comment je l'installe ?", <><a href={BUY_URL}>Achète Pli</a>, télécharge l&apos;app, ouvre-la, puis connecte ton compte Gmail.</>]
    : ["Je peux l'acheter maintenant ?", "Pas encore. L'app marche avec une boîte de démonstration, et les essais avec de vrais comptes Gmail viennent de commencer. Elle doit encore être signée par Apple et acceptée par Google."],
  ["Et si Google change ses règles ?", `Pli a besoin de l'accès que Google lui donne. Si un changement casse l'app, la réparation est gratuite pendant au moins ${FIXES} après l'achat. Si Google retirait cet accès, Pli ne pourrait plus lire ta boîte. Tes e-mails, eux, restent dans Gmail.`],
  ["Et si ça ne me va pas ?", `Tu es remboursé pendant ${REFUND}. Tu rouvres Gmail et tout est là : messages, libellés, brouillons. Tes rappels, tes choses à faire, tes vues et tes records, eux, sont seulement dans Pli.`],
  ["Qu'est-ce qu'il ne fait pas ?", "Il ne programme pas un envoi, et il ouvre une seule boîte Gmail à la fois. Il n'existe pas sur téléphone, et il ne lit pas les adresses qui ne sont pas chez Google."],
  ["La démo, c'est l'app Mac ?", "Non, c'est un aperçu dans ton navigateur. L'idée est la même, la boîte est inventée, et l'écran est un peu différent de celui de l'app Mac."],
  ["Je peux garder Gmail à côté ?", "Oui. Ce que tu lis, archives ou envoies dans Pli l'est aussi dans Gmail, sur le web comme sur ton téléphone."],
]

const LINK = "font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4"

export default function Home() {
  return (
    <main id="contenu">
      <div className="relative bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <div className="absolute inset-0 overflow-hidden"><Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" /></div>
        <SiteHeader />
        <div className="relative mx-auto flow-root max-w-7xl edge-5 pt-7 md:edge-8 lg:pt-6">
          <h1 className="font-display text-[length:var(--text-split)] leading-[0.96] font-extrabold tracking-[-0.04em]">Traite tes <br className="sm:hidden" />{glued("e-mails")} Gmail <br />plus vite, et <br className="sm:hidden" />avec plaisir</h1>
          <div className="mt-6 grid grid-cols-[minmax(0,1fr)] gap-7 md:mt-8 lg:grid-cols-[minmax(0,1fr)_auto] lg:items-start lg:gap-14">
            <p className="max-w-[46ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty">
              Pli est une app Mac. Chaque personne a sa discussion, en bulles. Un geste, tu passes à la suivante, et ta boîte se vide sous tes yeux. <strong className="font-bold">{PRICE} une seule fois, sans abonnement.</strong>
            </p>
            <div>
              <Actions><Link href="/#prix">Voir le prix</Link></Actions>
              <p className="mt-3 max-w-[46ch] font-medium text-pretty max-sm:text-center">{BUY_URL ? `Remboursé pendant ${REFUND}. La démo s'ouvre sans compte.` : "Pas encore en vente. La démo s'ouvre dans ton navigateur, sans compte."}</p>
            </div>
          </div>
          {/* La fenêtre dépasse sur la section suivante, comme une lettre qui sort de son enveloppe. */}
          <div className="relative mt-9 -mb-[var(--spacing-section)] md:mt-12">
            <Film {...OPENING} lead title="la scène d'ouverture" alt="L'app Mac de Pli avec la boîte de démonstration. On ouvre Karim : ses deux sujets s'affichent en bulles, chacun dans son cadre de couleur. La réponse « Oui, lundi c'est parfait ! » s'écrit et part.">
              <span className="text-muted-foreground">Scène montée à partir de l&apos;app, boîte inventée.</span>
            </Film>
          </div>
        </div>
      </div>

      <section aria-labelledby="difference" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 pt-[calc(var(--spacing-section)*2+4.5rem)] pb-[var(--spacing-section)] md:edge-8">
          <Exchange id="difference" question="Ça change quoi ?" answer="Une personne, pas un fil">
            Dans une boîte mail, l&apos;échange avec Karim est en morceaux, mélangé au reste. Dans Pli, il tient dans une seule discussion.
          </Exchange>
          <div className="mt-10 md:mt-12"><Fold /></div>
        </div>
      </section>

      <section aria-labelledby="finir" className="relative overflow-hidden bg-chat">
        <Lining seed="newsletters" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="finir" question="Plus vite, comment ?" answer={<>Un geste, et tu passes <br className="max-sm:hidden" />à la suivante</>}>
            « Faire le tri » ouvre tes discussions en grand, l&apos;une après l&apos;autre. Réponds, note ce qu&apos;il y a à faire, remets à plus tard ou archive. Tout s&apos;annule.
          </Exchange>

          <div className="mt-10 md:mt-14">
            <Film {...SORTING} title="la scène du tri" alt="L'app Mac de Pli pendant le tri : trois discussions passent en grand, l'une après l'autre. À la fin, l'enveloppe se ferme sur « Tout est traité », avec une réponse, un rappel et cinq discussions archivées.">
              Le nombre qui reste baisse à chaque geste. Au bout de 25, Pli te laisse souffler, et tu continues si tu veux. <span className="text-muted-foreground">Scène montée à partir de l&apos;app, avec une boîte inventée.</span>
            </Film>
          </div>

          <h3 className="mt-[var(--spacing-section)] font-display text-[length:var(--text-heading)] leading-[1.05] font-extrabold tracking-[-0.02em] text-balance">Et tu y prends goût</h3>
          <p className="mt-3 max-w-[56ch] text-[length:var(--text-lead)] leading-normal text-pretty">Ce qui prend deux minutes se règle tout de suite, et Pli retient tes progrès.</p>
          <div className="mt-7 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-9 lg:grid-cols-2 lg:gap-5">
            <Sprint />
            <div className="flex flex-col justify-between gap-8 rounded-[1.75rem] bg-mine p-5 text-mine-foreground sm:p-7">
              <div className="grid flex-1 place-items-center"><Card src={records} radius={36} sizes="(min-width: 1024px) 420px, (min-width: 520px) 420px, 88vw" className="max-w-[26rem]" alt="L'app Mac de Pli : la carte « Tes records », avec la semaine en cours, l'Inbox vidée le plus vite, le plus grand tri et la meilleure semaine." /></div>
              <div>
                <h4 className="font-display text-2xl font-extrabold tracking-tight">Tes records, rien qu&apos;à toi</h4>
                <p className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">Tu ne te compares qu&apos;à toi, et tout reste sur ton Mac. Si tu veux montrer une boîte vidée, Pli prépare une image sans nom ni adresse.</p>
              </div>
            </div>
          </div>
        </div>
      </section>

      <section aria-labelledby="attente" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="attente" question="Qui attend ma réponse ?" answer={<>Pli te le dit <br className="max-sm:hidden" />dès l&apos;ouverture</>}>
            Il relève les questions auxquelles tu n&apos;as pas répondu, et les tiennes restées sans réponse. Tout se passe sur ton Mac. Vide la liste, pour voir.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-14 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)] lg:gap-5">
            <Waiting />
            <TodoAndLater />
          </div>
        </div>
      </section>

      <section aria-labelledby="fichiers" className="relative overflow-hidden bg-chat">
        <Lining seed="pli" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="fichiers" question="Et le fichier qu'on m'a envoyé ?" answer={<>Au même endroit <br className="max-sm:hidden" />que vos échanges</>}>
            Dans Contacts, choisis quelqu&apos;un. Tout ce que vous vous êtes dit est là, et le volet à côté réunit vos fichiers, mois par mois.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] lg:items-center lg:gap-12">
            <dl className="grid gap-x-10 gap-y-7 max-lg:order-last md:max-lg:grid-cols-3">
              {CONTACTS.map(([name, text]) => <div key={name}><dt className="font-display text-2xl leading-tight font-extrabold tracking-tight">{name}</dt><dd className="mt-1.5 max-w-[44ch] text-[1.0625rem] text-pretty">{glued(text)}</dd></div>)}
            </dl>
            <Capture small={contactsSmall} large={contacts} alt="L'app Mac de Pli : le carnet de contacts, la discussion avec Karim et ses sujets en couleur, puis le volet avec une photo et une facture." />
          </div>
        </div>
      </section>

      <section aria-labelledby="gestes" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="gestes" question="Je peux tout faire sans rouvrir Gmail ?" answer="Pour le quotidien, oui">
            Tu écris, tu tries, tu cherches. Pour programmer un envoi, tu repasses par Gmail : Google ne l&apos;ouvre pas aux autres apps.
          </Exchange>
          <div className="mt-10 md:mt-14"><Gestures /></div>
        </div>
      </section>

      <section aria-labelledby="tri" className="relative overflow-hidden bg-chat">
        <Lining seed="prix" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="tri" question="Et les newsletters ?" answer={<>Rangées à part, <br className="max-sm:hidden" />archivées d&apos;un coup</>}>
            Les personnes d&apos;un côté&nbsp;; les reçus, alertes et newsletters de l&apos;autre. La pastille du Dock ne compte que les personnes. Si Pli se trompe, un clic droit corrige.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 md:grid-cols-[minmax(0,1118fr)_minmax(0,1200fr)] md:gap-5 lg:gap-8">
            <figure className="min-w-0">
              <Card src={batch} radius={40} sizes="(min-width: 1280px) 580px, (min-width: 768px) 46vw, 100vw" alt="L'app Mac de Pli : la carte « Newsletters et notifications ». Six expéditeurs cochés, une cloche barrée pour se désabonner, et un bouton « Archiver 6 sujets »." />
              <figcaption className="mt-4 max-w-[52ch] text-[1.0625rem] font-medium text-pretty">Décoche ce que tu gardes, archive le reste. La cloche barrée te désabonne, après une question.</figcaption>
            </figure>
            <figure className="min-w-0">
              {/* Au téléphone, seule la newsletter ouverte reste dans le cadre. */}
              <div className="aspect-[1200/1136] overflow-hidden rounded-xl shadow-2xl shadow-[oklch(0.2_0_0/0.25)] max-sm:aspect-[1064/1370] md:rounded-2xl"><Image src={news} sizes="(min-width: 1280px) 880px, (min-width: 768px) 70vw, (min-width: 640px) 140vw, 200vw" alt="L'app Mac de Pli : le dossier Notifications, avec une newsletter ouverte, sa photo et son titre." className="size-full object-cover object-right max-sm:-ml-[99.25%] max-sm:h-auto max-sm:w-[199.25%] max-sm:max-w-none" /></div>
              <figcaption className="mt-4 max-w-[52ch] text-[1.0625rem] font-medium text-pretty">Une newsletter garde sa mise en page. Tu peux aussi l&apos;ouvrir en grand, sans quitter la discussion.</figcaption>
            </figure>
          </div>
          <div className="mt-14 grid grid-cols-[minmax(0,1fr)] items-center gap-8 rounded-[1.75rem] bg-sidebar p-5 text-sidebar-foreground sm:p-7 md:mt-20 md:grid-cols-2 lg:gap-14 lg:p-12">
            <div>
              <h3 className="font-display text-[length:var(--text-heading)] leading-[1.05] font-extrabold tracking-[-0.02em] text-balance text-sidebar-accent-foreground">Trop de retard&nbsp;? <br />Repars à neuf</h3>
              <p className="mt-4 max-w-[46ch] text-[1.0625rem] text-pretty">Un bouton archive tout ce qui a plus d&apos;une semaine, d&apos;un mois ou de trois mois. Les questions sans réponse, les favoris et les rappels restent là.</p>
              <p className="mt-3 max-w-[46ch] text-[1.0625rem] text-pretty">Rien n&apos;est supprimé. Pendant quatre semaines, tu peux tout remettre.</p>
            </div>
            <Card src={fresh} radius={36} sizes="(min-width: 1280px) 420px, (min-width: 768px) 42vw, 90vw" alt="L'app Mac de Pli : la carte « Repartir à neuf ». 46 sujets de plus d'un mois quittent Inbox, une question sans réponse et un favori restent." />
          </div>
        </div>
      </section>

      <section aria-labelledby="apparence" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="apparence" question="Je peux le mettre à mon goût ?" answer={<>Clair, sombre, <br className="max-sm:hidden" />avec ton propre fond</>}>Trois thèmes, trois listes, et le fond que tu veux : un motif, une couleur unie ou une photo à toi. Choisis, l&apos;image change.</Exchange>
          <div className="mt-10 md:mt-12"><Taste /></div>
        </div>
      </section>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/60" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="donnees" question="Et mes e-mails, ils passent par où ?" answer={<>Gmail, puis ton Mac, <br />et c&apos;est tout</>} className="[&_h2]:text-sidebar-accent-foreground">L&apos;app parle directement à Google, sans serveur de Pli entre les deux.</Exchange>
          <ol className="mt-10 grid gap-8 md:mt-14 md:grid-cols-2 md:gap-0">
            {ROUTE.map(([place, text], i) => (
              <li key={place} className="relative pl-9 md:pt-10 md:pr-10 md:pl-0">
                <span aria-hidden className="absolute top-1.5 left-0 size-5 rounded-full bg-sidebar-primary md:top-0" />
                {i === 0 ? <span aria-hidden className="absolute top-8 bottom-[-1.75rem] left-[8px] w-1 rounded-full bg-sidebar-primary/45 md:top-[8px] md:right-1.5 md:bottom-auto md:left-6.5 md:h-1 md:w-auto" /> : null}
                <h3 className="font-display text-2xl font-extrabold tracking-tight text-sidebar-accent-foreground">{place}</h3>
                <p className="mt-2 max-w-[46ch] text-[1.0625rem] text-pretty">{glued(text)}</p>
              </li>
            ))}
          </ol>
          <dl className="mt-14 grid gap-x-10 gap-y-7 text-[1.0625rem] md:mt-20 md:grid-cols-3">
            {GUARDS.map(([name, text]) => <div key={name}><dt className="text-[1.1875rem] font-bold text-sidebar-accent-foreground">{name}</dt><dd className="mt-1 max-w-[44ch] text-pretty">{glued(text)}</dd></div>)}
          </dl>
          <p className="mt-12 max-w-[64ch] text-[1.0625rem] text-pretty">
            Pas de publicité, pas de mesure d&apos;audience, pas d&apos;intelligence artificielle qui passe derrière toi. Le code est public, <a href={REPO_URL} className={LINK}>va vérifier</a>, ou lis la <Link href="/confidentialite" className={LINK}>page confidentialité</Link>.
          </p>
        </div>
      </section>

      <section aria-labelledby="prix" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="prix" question={BUY_URL ? "Combien ça coûte ?" : "Combien ça va coûter ?"} answer={<>Tu paies une fois, <br className="max-sm:hidden" />tu gardes l&apos;app</>}>Un seul prix, pas d&apos;abonnement, pas de compte à créer chez Pli.</Exchange>
          <div className="mt-10 md:mt-14"><Offer /></div>
        </div>
      </section>

      <div className="relative bg-chat">
        <Lining seed="newsletters" />
        <div className="relative mx-auto max-w-7xl edge-5 pt-[var(--spacing-section)] md:edge-8"><Answers id="questions" title="Questions" items={ANSWERS} /></div>
      </div>

      <TryDemo />
    </main>
  )
}

/** Une grande capture de l'app. Au téléphone, une image plus étroite la remplace, pour rester lisible. */
function Capture({ small, large, alt }: { small: StaticImageData; large: StaticImageData; alt: string }) {
  const { props: narrow } = getImageProps({ src: small, alt, sizes: "100vw" })
  const { props: wide } = getImageProps({ src: large, alt, sizes: "(min-width: 1280px) 790px, (min-width: 1024px) 62vw, 100vw" })
  return (
    <picture className="min-w-0 self-start overflow-hidden rounded-xl shadow-2xl shadow-[oklch(0.2_0_0/0.25)] md:rounded-2xl">
      <source media="(max-width: 639px)" srcSet={narrow.srcSet} sizes={narrow.sizes} width={narrow.width} height={narrow.height} />
      {/* eslint-disable-next-line @next/next/no-img-element -- `next/image` ne sait pas changer d'image selon la largeur */}
      <img {...wide} alt={alt} className="h-auto w-full" />
    </picture>
  )
}

/** Une carte de l'app, détourée. `radius` est son arrondi dans l'image, pour qu'il suive à toutes les tailles. */
function Card({ src, radius, sizes, alt, className }: { src: StaticImageData; radius: number; sizes: string; alt: string; className?: string }) {
  return <Image src={src} sizes={sizes} alt={alt} style={{ borderRadius: `${(100 * radius) / src.width}% / ${(100 * radius) / src.height}%` }} className={cn("h-auto w-full shadow-2xl ring-1 shadow-[oklch(0.2_0_0/0.3)] ring-white/12", className)} />
}
