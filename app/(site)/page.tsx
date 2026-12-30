import type { Metadata } from "next"
import Image, { type StaticImageData } from "next/image"
import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"
import { Answers } from "@/components/site/answers"
import { ForMyAI } from "@/components/site/brief"
import { Closing } from "@/components/site/closing"
import { Exchange, glued } from "@/components/site/exchange"
import { Film, type Shot } from "@/components/site/film"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Gestures, NewTask } from "@/components/site/gestures"
import { Offer } from "@/components/site/offer"
import { Sprint } from "@/components/site/sprint"
import { Taste } from "@/components/site/taste"
import { Week } from "@/components/site/week"
import { BUY_URL, FIXES, PRICE, REFUND } from "@/lib/offer"
import { REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import homeStart from "@/public/mac/film/accueil-debut.webp"
import homeEnd from "@/public/mac/film/accueil-fin.webp"
import homeSmallStart from "@/public/mac/film/accueil-petit-debut.webp"
import homeSmallEnd from "@/public/mac/film/accueil-petit-fin.webp"
import peopleStart from "@/public/mac/film/contacts-debut.webp"
import peopleEnd from "@/public/mac/film/contacts-fin.webp"
import peopleSmallStart from "@/public/mac/film/contacts-petit-debut.webp"
import peopleSmallEnd from "@/public/mac/film/contacts-petit-fin.webp"
import openingStart from "@/public/mac/film/ouverture-debut.webp"
import openingEnd from "@/public/mac/film/ouverture-fin.webp"
import openingSmallStart from "@/public/mac/film/ouverture-petit-debut.webp"
import openingSmallEnd from "@/public/mac/film/ouverture-petit-fin.webp"
import sortingStart from "@/public/mac/film/tri-debut.webp"
import sortingEnd from "@/public/mac/film/tri-fin.webp"
import sortingSmallStart from "@/public/mac/film/tri-petit-debut.webp"
import sortingSmallEnd from "@/public/mac/film/tri-petit-fin.webp"
import todo from "@/public/mac/afaire.webp"
import fresh from "@/public/mac/neuf.webp"
import batch from "@/public/mac/newsletters.webp"
import news from "@/public/mac/notifications.webp"
import reply from "@/public/mac/repondre.webp"
import replySmall from "@/public/mac/repondre-petit.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Traite tes e-mails Gmail plus vite, et avec plaisir`,
  description: "Avec Pli 2 pour Mac, tes e-mails Gmail se lisent en bulles. Une discussion par personne. Un seul paiement, sans abonnement.",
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

const HOME: { large: Shot; small: Shot } = {
  large: { video: "/mac/film/accueil.mp4", start: homeStart, end: homeEnd },
  small: { video: "/mac/film/accueil-petit.mp4", start: homeSmallStart, end: homeSmallEnd },
}
const PEOPLE: { large: Shot; small: Shot } = {
  large: { video: "/mac/film/contacts.mp4", start: peopleStart, end: peopleEnd },
  small: { video: "/mac/film/contacts-petit.mp4", start: peopleSmallStart, end: peopleSmallEnd },
}

const ROUTE: [place: string, text: string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli les lit là où ils sont."],
  ["Ton Mac", "Il garde une copie des derniers mois, pour s'ouvrir vite et sans réseau. L'accès à Gmail est rangé dans le Trousseau. Quand tu te déconnectes, les deux sont effacés."],
]

type Point = [title: string, text: string]

const GUARDS: Point[] = [
  ["Images distantes", "Les images de suivi d’un pixel ne se chargent pas. Tu choisis si tu veux charger les autres images distantes."],
  ["Liens trompeurs", "Si un lien affiche une adresse et en ouvre une autre, Pli te demande confirmation."],
  ["Adresse de réponse", "Si ta réponse doit partir ailleurs qu'à l'expéditeur affiché, Pli te le dit avant l'envoi."],
]

const READING: Point[] = [
  ["Le sujet reste en haut", "Vous parlez de deux choses à la fois ? Une étiquette de couleur te dit laquelle tu lis."],
  ["Seulement ce qu'on t'a écrit", "La signature, l'échange recopié dessous et la fin d'un très long message se replient. L'e-mail entier reste à un clic."],
  ["À toi de choisir", "« Envoyer » laisse la discussion dans Inbox. Pour la ranger en répondant, ouvre le menu à côté et choisis « Envoyer et archiver »."],
]

const WAITING: Point[] = [
  ["À répondre", "Réponds sur place. Si la question est réglée, clique sur la coche « C’est bon, retirer d’ici »."],
  ["À relancer", "Dans la discussion, choisis « Envoyer et suivre… » et fixe une date. Si personne ne répond, Pli te le rappelle ce jour-là."],
  ["Statistiques", "Ouvre cet onglet pour comparer les e-mails reçus et traités, par mois ou par semaine."],
]

const CONTACTS: Point[] = [
  ["Tous vos sujets", "Reçus, envoyés, archivés ou à plusieurs, dans une seule discussion. Chacun garde sa couleur."],
  ["Le bon fichier", "Cherche par nom, sépare documents et photos, ou remonte au message d'où il vient."],
  ["Tous vos échanges d’un coup", "Fais un clic droit sur le contact pour tout archiver, tout marquer comme lu ou ajouter un libellé. Tu peux annuler."],
]

const ANSWERS: [string, React.ReactNode][] = [
  BUY_URL
    ? ["Comment je l'installe ?", <><a href={BUY_URL}>Achète Pli</a>, télécharge l&apos;app, ouvre-la, puis connecte ton compte Gmail.</>]
    : ["Je peux l'acheter maintenant ?", "Pas encore. On teste Pli sur un vrai compte Gmail. Il reste à faire valider l’app par Apple et Google."],
  ["Et si Google change ses règles ?", `Pli a besoin de l'accès que Google lui donne. Si un changement casse l'app, la réparation est gratuite pendant au moins ${FIXES} après l'achat. Si Google retirait cet accès, Pli ne pourrait plus lire ta boîte. Tes e-mails, eux, restent dans Gmail.`],
  ["Et si ça ne me va pas ?", `Tu peux demander un remboursement pendant ${REFUND}. Dans Gmail, tu retrouves tes messages, tes libellés et les brouillons enregistrés. Les tâches et les vues de Pli n’y apparaissent pas.`],
  ["Qu'est-ce qu'il ne fait pas ?", "Pli ouvre une seule boîte Gmail à la fois, avec ses différentes adresses. Il ne programme pas les envois. La version iPhone existe, mais elle n’est pas encore distribuée."],
  ["Je peux garder Gmail à côté ?", "Oui. Ce que tu lis, archives ou envoies dans Pli l'est aussi dans Gmail, sur le web comme sur ton téléphone."],
]

const REPLYING = "Dans Pli 2 sur Mac, Camille répond à Karim sous le sujet « Refonte du site ». Pli propose un rappel pour ce soir au-dessus du bouton « Envoyer »."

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
              Dans Pli 2 pour Mac, chaque personne a sa discussion, en bulles. En mode tri, un geste suffit pour passer à la suivante. <strong className="font-bold">{PRICE} une seule fois, sans abonnement.</strong>
            </p>
            <div>
              <Actions />
              <p className="mt-3 max-w-[46ch] font-medium text-pretty max-sm:text-center">{BUY_URL ? `Remboursé pendant ${REFUND}.` : "Pas encore en vente. Regarde Pli à l'œuvre, juste en dessous."}</p>
            </div>
          </div>
          {/* La fenêtre dépasse sur la section suivante, comme une lettre qui sort de son enveloppe. */}
          <div className="relative mt-9 -mb-[var(--spacing-section)] md:mt-12">
            <Film {...OPENING} lead brief title="la scène d'ouverture" alt="Dans la boîte de démonstration de Pli 2 sur Mac, Camille ouvre la discussion avec Karim. Deux étiquettes séparent la facture et la refonte du site. Sa réponse apparaît dans une bulle jaune.">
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
          <div className="mt-14 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-20 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] lg:items-center lg:gap-12">
            <Points items={READING} beside />
            <div className="min-w-0">
              <Window src={reply} alt={REPLYING} sizes="(min-width: 1280px) 800px, 100vw" frame="max-sm:hidden" />
              <Window src={replySmall} alt={REPLYING} sizes="100vw" frame="aspect-[4/5] sm:hidden" />
            </div>
          </div>
        </div>
      </section>

      <section aria-labelledby="finir" className="relative overflow-hidden bg-chat">
        <Lining seed="newsletters" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="finir" question="Plus vite, comment ?" answer={<>Un geste, et tu passes <br className="max-sm:hidden" />à la suivante</>}>
            «&nbsp;Faire le tri&nbsp;» ouvre tes discussions en grand, l&apos;une après l&apos;autre. «&nbsp;Envoyer et archiver&nbsp;» te fait passer à la suivante. Tu peux aussi noter une tâche ou archiver sans répondre.
          </Exchange>

          <div className="mt-10 md:mt-14">
            <Film {...SORTING} title="la scène du tri" alt="Dans « Faire le tri » sur Mac, Camille répond à Sofia et archive la discussion. Elle transforme la demande du Cabinet Verdier en tâche pour demain, puis archive le dernier échange. L’enveloppe se ferme sur « Tout est trié ».">
              Le compteur indique ce qu’il reste à trier. Après 25 discussions, Pli te demande si tu continues. <span className="text-muted-foreground">Scène montée à partir de l&apos;app, avec une boîte inventée.</span>
            </Film>
          </div>

          <h3 className="mt-[var(--spacing-section)] font-display text-[length:var(--text-heading)] leading-[1.05] font-extrabold tracking-[-0.02em] text-balance">Et tu y prends goût</h3>
          <p className="mt-3 max-w-[56ch] text-[length:var(--text-lead)] leading-normal text-pretty">Ce qui prend deux minutes se règle tout de suite, et ta semaine avance sous tes yeux.</p>
          <div className="mt-7 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-9 lg:grid-cols-2 lg:gap-5">
            <Sprint />
            <Week />
          </div>
        </div>
      </section>

      <section aria-labelledby="attente" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="attente" question="Par où je commence ?" answer={<>Par les gens <br className="max-sm:hidden" />qui t&apos;attendent</>}>
            Dans «&nbsp;Aujourd’hui&nbsp;», l’onglet «&nbsp;Priorités&nbsp;» réunit les questions en attente, tes relances et tes tâches.
          </Exchange>
          <div className="mt-10 md:mt-14">
            <Film {...HOME} title="les priorités du jour" alt="Dans « Aujourd’hui » sur Mac, Camille répond à Karim depuis « Priorités ». La question de Léa s’ouvre à son tour. Les tâches sont à droite.">
              Pli repère les demandes avec des règles simples, sur ton Mac. Une question tournée autrement peut lui échapper. <span className="text-muted-foreground">Scène montée à partir de l&apos;app, avec une boîte inventée.</span>
            </Film>
          </div>
          <Points items={WAITING} className="mt-12 md:mt-14" />
        </div>
      </section>

      <section aria-labelledby="afaire" className="relative overflow-hidden bg-chat">
        <Lining seed="prix" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="afaire" question="Et ce qui demande du travail ?" answer={<>Une tâche, et l&apos;e&#x2060;-&#x2060;mail <br className="max-sm:hidden" />revient le bon jour</>}>
            Appuie sur T et choisis une date. Avec «&nbsp;Enregistrer et archiver&nbsp;», l’e-mail quitte Inbox jusqu’au jour choisi.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-14 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)] lg:gap-5">
            <Window src={todo} sizes="(min-width: 640px) 1300px, 360vw" frame="max-sm:aspect-[2/3] sm:max-lg:aspect-[16/10]" crop="max-sm:h-auto max-sm:w-[353%] max-sm:max-w-none max-sm:-ml-[64.4%] lg:absolute lg:inset-y-0 lg:left-0 lg:h-full lg:w-auto lg:max-w-none lg:-translate-x-[18.2%]" alt="L'app Mac de Pli : la liste À faire, rangée jour par jour : en retard, aujourd'hui, sans date, lundi. Une tâche est choisie, et l'e-mail de Karim d'où elle vient est ouvert à côté." />
            <NewTask />
          </div>
          <div className="mt-4 lg:mt-5"><ForMyAI /></div>
        </div>
      </section>

      <section aria-labelledby="fichiers" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="fichiers" question="Et le fichier qu'on m'a envoyé ?" answer={<>Au même endroit <br className="max-sm:hidden" />que vos échanges</>}>
            Ouvre Contacts avec ⌘9 et choisis quelqu’un. Tout ce que vous vous êtes dit est là, et le volet à côté réunit vos fichiers, mois par mois.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)] lg:items-center lg:gap-12">
            <Points items={CONTACTS} beside />
            <Film {...PEOPLE} brief title="la scène des contacts" alt="Dans Contacts sur Mac, Camille choisit Karim. Elle filtre leurs six pièces jointes avec « Documents », puis clique sur « Tout » pour retrouver aussi les trois photos.">
              <span className="text-muted-foreground">Scène montée à partir de l&apos;app, avec une boîte inventée.</span>
            </Film>
          </div>
        </div>
      </section>

      <section aria-labelledby="tri" className="relative overflow-hidden bg-chat">
        <Lining seed="prix" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="tri" question="Et les newsletters ?" answer={<>Rangées à part, <br className="max-sm:hidden" />archivées d&apos;un coup</>}>
            Ouvre Notifications pour retrouver tes reçus, alertes et newsletters. Pour changer la catégorie d’un expéditeur, fais un clic droit sur la discussion.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 md:grid-cols-[minmax(0,1684fr)_minmax(0,1928fr)] md:gap-5 lg:gap-8">
            <figure className="min-w-0">
              <Card src={batch} radius={62} sizes="(min-width: 1280px) 580px, (min-width: 768px) 46vw, 100vw" alt="L'app Mac de Pli : la carte « Faire le ménage ». Les newsletters, les publicités et les réseaux sont cochés ; les notifications, avec un colis et un billet de train, ne le sont pas. En bas, un bouton « Archiver 3 sujets »." />
              <figcaption className="mt-4 max-w-[52ch] text-[1.0625rem] font-medium text-pretty">Ce qui est coché quitte Inbox. Tes colis, billets et relevés restent, sauf si tu les coches.</figcaption>
            </figure>
            <figure className="min-w-0 max-md:hidden">
              <div className="aspect-[1668/1600] overflow-hidden rounded-2xl shadow-2xl shadow-[oklch(0.2_0_0/0.25)]"><Image src={news} sizes="(min-width: 1280px) 880px, 70vw" alt="L'app Mac de Pli : le dossier Notifications, avec une newsletter ouverte, sa photo et son titre." className="size-full object-cover object-right" /></div>
              <figcaption className="mt-4 max-w-[52ch] text-[1.0625rem] font-medium text-pretty">Une newsletter garde sa mise en page. Tu peux aussi l&apos;ouvrir en grand, sans quitter la discussion.</figcaption>
            </figure>
          </div>
          <div className="mt-14 grid grid-cols-[minmax(0,1fr)] items-center gap-8 rounded-[1.75rem] bg-sidebar p-5 text-sidebar-foreground sm:p-7 md:mt-20 md:grid-cols-2 lg:gap-14 lg:p-12">
            <div>
              <h3 className="font-display text-[length:var(--text-heading)] leading-[1.05] font-extrabold tracking-[-0.02em] text-balance text-sidebar-accent-foreground">Trop de retard&nbsp;? <br />Repars à neuf</h3>
              <p className="mt-4 max-w-[46ch] text-[1.0625rem] text-pretty">Un bouton archive tout ce qui a plus d&apos;une semaine, d&apos;un mois ou de trois mois. Les questions sans réponse, les favoris et les choses à faire restent là.</p>
              <p className="mt-3 max-w-[46ch] text-[1.0625rem] text-pretty">Rien n&apos;est supprimé. Pendant quatre semaines, tu peux tout remettre.</p>
            </div>
            <Card src={fresh} radius={62} sizes="(min-width: 1280px) 420px, (min-width: 768px) 42vw, 90vw" alt="L'app Mac de Pli : la carte « Repartir à neuf ». 46 sujets de plus d'un mois quittent Inbox, une question sans réponse et un favori restent." />
          </div>
        </div>
      </section>

      <section aria-labelledby="gestes" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="gestes" question="Je peux tout faire sans rouvrir Gmail ?" answer="Pour le quotidien, oui">
            Tu écris, tu tries, tu cherches. Pour programmer un envoi, repasse par Gmail.
          </Exchange>
          <div className="mt-10 md:mt-14"><Gestures /></div>
        </div>
      </section>

      <section aria-labelledby="apparence" className="relative overflow-hidden bg-chat">
        <Lining seed="pli" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="apparence" question="Je peux le mettre à mon goût ?" answer={<>Clair, sombre, <br className="max-sm:hidden" />avec ton propre fond</>}>Trois thèmes, trois listes, et le fond que tu veux : un motif, une couleur unie ou une photo à toi. Choisis, l&apos;image change.</Exchange>
          <div className="mt-10 md:mt-12"><Taste /></div>
        </div>
      </section>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/60" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="donnees" question="Et mes e-mails, ils passent par où ?" answer={<>De Gmail <br />à ton Mac</>} className="[&_h2]:text-sidebar-accent-foreground">Tes messages arrivent directement de Google, sans serveur de Pli entre les deux. Les logos viennent des sites des entreprises. Les images distantes des e-mails sont bloquées par défaut.</Exchange>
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
            Pas de publicité, pas de mesure d&apos;audience. Aucune intelligence artificielle ne lit tes e&#x2060;-&#x2060;mails, sauf si tu branches la tienne dans les réglages. Le code est public, <a href={REPO_URL} className={LINK}>va vérifier</a>, ou lis la <Link href="/confidentialite" className={LINK}>page confidentialité</Link>.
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

      <Closing />
    </main>
  )
}

/** Une carte de l'app, détourée. `radius` est son arrondi dans l'image, pour qu'il suive à toutes les tailles. */
function Card({ src, radius, sizes, alt, className }: { src: StaticImageData; radius: number; sizes: string; alt: string; className?: string }) {
  return <Image src={src} sizes={sizes} alt={alt} style={{ borderRadius: `${(100 * radius) / src.width}% / ${(100 * radius) / src.height}%` }} className={cn("h-auto w-full shadow-2xl ring-1 shadow-[oklch(0.2_0_0/0.3)] ring-white/12", className)} />
}

/** Trois points courts. `beside` : à côté d'une image, en colonne sur ordinateur et sous elle au téléphone. */
function Points({ items, beside, className }: { items: Point[]; beside?: boolean; className?: string }) {
  return (
    <dl className={cn("grid gap-x-10 gap-y-7", beside ? "max-lg:order-last md:max-lg:grid-cols-3" : "md:grid-cols-3", className)}>
      {items.map(([name, text]) => <div key={name}><dt className="font-display text-2xl leading-tight font-extrabold tracking-tight text-balance">{name}</dt><dd className="mt-1.5 max-w-[44ch] text-[1.0625rem] text-pretty">{glued(text)}</dd></div>)}
    </dl>
  )
}

/** Une fenêtre de l'app. Au téléphone, on cadre la partie utile au lieu de réduire toute la fenêtre : `frame` règle la boîte, `crop` l'image dedans. */
function Window({ src, alt, sizes, frame, crop }: { src: StaticImageData; alt: string; sizes: string; frame?: string; crop?: string }) {
  return (
    <div className={cn("relative min-w-0 overflow-hidden rounded-2xl bg-sidebar shadow-2xl shadow-[oklch(0.2_0_0/0.3)]", frame)}>
      <Image src={src} alt={alt} sizes={sizes} className={cn("size-full object-cover", crop)} />
    </div>
  )
}
