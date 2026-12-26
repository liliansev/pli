import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"
import { Answers } from "@/components/site/answers"
import { Exchange } from "@/components/site/exchange"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Gestures, LaterAndKeys } from "@/components/site/gestures"
import { Offer } from "@/components/site/offer"
import { Taste } from "@/components/site/taste"
import { TryDemo } from "@/components/site/try-demo"
import { Waiting } from "@/components/site/waiting"
import { BUY_URL, FIXES, PRICE, REFUND } from "@/lib/offer"
import { MAC_READY, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import mail from "@/public/mac/email.webp"
import news from "@/public/mac/notifications.webp"
import opening from "@/public/mac/ouverture.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Gmail comme une app de messagerie, sur Mac`,
  description: "Une app Mac pour gérer Gmail comme une messagerie : tu ouvres une personne, et tous vos échanges s'enchaînent en bulles. Un seul paiement, sans abonnement. Démo sans compte.",
  alternates: { canonical: "/" },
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

/** Ce qui arrive dans l'app Mac. Rien ne s'affiche tant que `MAC_READY` ne le dit pas prêt. */
const NEXT = ([
  ["triage", "Faire le tri", "Une discussion à la fois, et un compteur qui descend. À zéro, c'est fini."],
  ["todo", "À faire", "Ce qu'un e-mail te demande devient une ligne à cocher."],
  ["freshStart", "Repartir à neuf", "Archive tout l'ancien d'un coup, et commence avec une boîte vide."],
  ["appleReminders", "Rappels d'Apple", "Si tu veux, tes choses à faire vont aussi dans l'app Rappels."],
] as const).filter(([key]) => MAC_READY[key])

const ANSWERS: [string, React.ReactNode][] = [
  BUY_URL
    ? ["Comment je l'installe ?", <><a href={BUY_URL}>Achète Pli</a>, télécharge l&apos;app, ouvre-la, puis connecte ton compte Gmail.</>]
    : ["Je peux l'acheter maintenant ?", "Pas encore. L'app marche avec une boîte de démonstration, et les essais avec de vrais comptes Gmail viennent de commencer. Elle doit encore être signée par Apple et acceptée par Google."],
  ["Et si Google change ses règles ?", `Pli a besoin de l'accès que Google lui donne. Si un changement casse l'app, la réparation est gratuite pendant au moins ${FIXES} après l'achat. Si Google retirait cet accès, Pli ne pourrait plus lire ta boîte. Tes e-mails, eux, restent dans Gmail.`],
  ["Et si ça ne me va pas ?", `Tu es remboursé pendant ${REFUND}. Tu rouvres Gmail et tout est là : messages, libellés, brouillons. Tes rappels et tes vues, eux, sont seulement dans Pli.`],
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
          <h1 className="font-display text-[length:var(--text-split)] leading-[0.96] font-extrabold tracking-[-0.04em]">Gère ta boîte <br className="sm:hidden" />Gmail <br className="max-sm:hidden" />comme <br className="sm:hidden" />une app de <br className="sm:hidden" />messagerie</h1>
          <div className="mt-6 grid grid-cols-[minmax(0,1fr)] gap-7 md:mt-8 lg:grid-cols-[minmax(0,1fr)_auto] lg:items-start lg:gap-14">
            <p className="max-w-[46ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty">
              Pli est une app Mac. Tu ouvres une personne, tous vos échanges s&apos;enchaînent en bulles, et tu réponds comme à un message. <strong className="font-bold">{PRICE} une seule fois, sans abonnement.</strong>
            </p>
            <div>
              <Actions><Link href="/#prix">Voir le prix</Link></Actions>
              <p className="mt-3 max-w-[46ch] font-medium text-pretty max-sm:text-center">{BUY_URL ? `Remboursé pendant ${REFUND}. La démo s'ouvre sans compte.` : "Pas encore en vente. La démo s'ouvre dans ton navigateur, sans compte."}</p>
            </div>
          </div>
          {/* La fenêtre dépasse sur la section suivante, comme une lettre qui sort de son enveloppe. Au téléphone, on cadre la discussion : la fenêtre entière y serait illisible. */}
          <div className="relative mt-9 -mb-[var(--spacing-section)] overflow-hidden rounded-2xl shadow-2xl shadow-[oklch(0.2_0_0/0.4)] max-sm:aspect-[1024/1216] md:mt-12">
            <Image src={opening} priority sizes="(min-width: 1280px) 1216px, (min-width: 640px) 100vw, 210vw" alt="L'app Mac de Pli avec la boîte de démonstration : les dossiers à gauche, la liste des personnes au milieu et la discussion avec Léa, en bulles." className="h-auto w-full max-sm:-ml-[107%] max-sm:w-[207%] max-sm:max-w-none" />
          </div>
        </div>
      </div>

      <section aria-labelledby="difference" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 pt-[calc(var(--spacing-section)*2)] pb-[var(--spacing-section)] md:edge-8">
          <Exchange id="difference" question="Ça change quoi ?" answer="Une personne, pas un fil">
            Dans une boîte mail, l&apos;échange avec Karim est en morceaux, mélangé au reste. Dans Pli, il tient dans une seule discussion.
          </Exchange>
          <div className="mt-10 md:mt-12"><Fold /></div>
        </div>
      </section>

      <section aria-labelledby="finir" className="relative overflow-hidden bg-chat">
        <Lining seed="newsletters" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="finir" question="Et je vais enfin en venir à bout ?" answer="Tu vois ce qu'il te reste à faire">
            Pli relève les questions auxquelles tu n&apos;as pas répondu, et les tiennes restées sans réponse. Vide la liste ci-dessous, pour voir.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-4 md:mt-14 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)] lg:gap-5">
            <Waiting />
            <LaterAndKeys />
          </div>
          {NEXT.length ? (
            <dl className="mt-10 grid gap-x-10 gap-y-7 sm:grid-cols-2 lg:mt-14">
              {NEXT.map(([key, name, text]) => <div key={key}><dt className="font-display text-2xl font-extrabold tracking-tight">{name}</dt><dd className="mt-1.5 max-w-[50ch] text-[1.0625rem] text-pretty">{text}</dd></div>)}
            </dl>
          ) : null}
        </div>
      </section>

      <section aria-labelledby="gestes" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="gestes" question="Je peux tout faire sans rouvrir Gmail ?" answer="Pour le quotidien, oui">
            Tu écris, tu tries, tu cherches, tu retrouves un fichier. Pour programmer un envoi, tu repasses par Gmail : Google ne l&apos;ouvre pas aux autres apps.
          </Exchange>
          <div className="mt-10 md:mt-14"><Gestures /></div>
        </div>
      </section>

      <section aria-labelledby="tri" className="relative overflow-hidden bg-chat">
        <Lining seed="prix" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="tri" question="Et les newsletters ?" answer={<>Rangées à part, <br className="max-sm:hidden" />sans te déranger</>}>
            Les personnes d&apos;un côté&nbsp;; les reçus, alertes et newsletters de l&apos;autre. La pastille du Dock ne compte que les personnes. Si Pli se trompe, un clic droit corrige.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 md:grid-cols-[minmax(0,974fr)_minmax(0,2120fr)] md:gap-5">
            <Shot src={news} sizes="(min-width: 768px) 32vw, 100vw" alt="L'app Mac de Pli : le dossier Notifications, avec une newsletter, un colis, un billet de train et un relevé de banque." frame="max-md:aspect-square" image="object-left-top">Un dossier Notifications, à part des personnes.</Shot>
            <Shot src={mail} sizes="(min-width: 768px) 65vw, 140vw" alt="L'app Mac de Pli : une newsletter ouverte en grand dans une carte, avec sa photo et son titre." frame="max-md:aspect-[8/7]" image="object-[52%_50%]">Un e-mail mis en page s&apos;ouvre en grand, sans quitter la discussion.</Shot>
          </div>
        </div>
      </section>

      <section aria-labelledby="apparence" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="apparence" question="Je peux le mettre à mon goût ?" answer={<>Choisis, <br className="max-sm:hidden" />l&apos;image suit</>}>Trois thèmes, trois listes, en clair ou en sombre. Chaque image est une vraie capture de l&apos;app Mac.</Exchange>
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
                <p className="mt-2 max-w-[46ch] text-[1.0625rem] text-pretty">{text}</p>
              </li>
            ))}
          </ol>
          <dl className="mt-14 grid gap-x-10 gap-y-7 text-[1.0625rem] md:mt-20 md:grid-cols-3">
            {GUARDS.map(([name, text]) => <div key={name}><dt className="text-[1.1875rem] font-bold text-sidebar-accent-foreground">{name}</dt><dd className="mt-1 max-w-[44ch] text-pretty">{text}</dd></div>)}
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

function Shot({ src, sizes, alt, frame, image, children }: { src: typeof mail; sizes: string; alt: string; /** Cadrage au téléphone. */ frame: string; image: string; children: string }) {
  return (
    <figure className="min-w-0">
      <div className={cn("overflow-hidden rounded-xl shadow-2xl shadow-[oklch(0.2_0_0/0.25)] md:rounded-2xl", frame)}><Image src={src} sizes={sizes} alt={alt} className={cn("size-full object-cover", image)} /></div>
      <figcaption className="mt-4 text-[1.0625rem] font-medium text-pretty">{children}</figcaption>
    </figure>
  )
}
