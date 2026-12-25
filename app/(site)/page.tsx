import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { Actions } from "@/components/site/actions"
import { Answers } from "@/components/site/answers"
import { Exchange } from "@/components/site/exchange"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Gestures } from "@/components/site/gestures"
import { Taste } from "@/components/site/taste"
import { TryDemo } from "@/components/site/try-demo"
import { MAC_CODE_URL, MAC_DOWNLOAD_URL, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import mail from "@/public/mac/email.webp"
import news from "@/public/mac/notifications.webp"
import opening from "@/public/mac/ouverture.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Gmail comme une app de messagerie, sur Mac`,
  description: "Une app Mac gratuite pour gérer Gmail comme une messagerie : tu ouvres une personne, et tous vos échanges s'enchaînent en bulles. Code public, démo sans compte.",
  alternates: { canonical: "/" },
}

const ROUTE: [string, string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli les lit là où ils sont."],
  ["Ton Mac", "Il garde une copie des messages lus, pour s'ouvrir vite et sans réseau. L'accès à Gmail est rangé dans le Trousseau. Quand tu te déconnectes, les deux sont effacés."],
]

const NEEDS = ["Un Mac avec macOS 14 ou plus récent.", "Une adresse Gmail, ou une adresse d'entreprise sous Google Workspace."]

const STATE = [
  "L'app marche avec la boîte de démonstration. Les essais avec un vrai compte Gmail viennent de commencer.",
  "Avant le téléchargement, il reste à la faire signer par Apple et valider par Google. On n'a pas de date à te donner.",
]

const ANSWERS: [string, React.ReactNode][] = [
  MAC_DOWNLOAD_URL
    ? ["Comment je l'installe ?", <><a href={MAC_DOWNLOAD_URL}>Télécharge l&apos;app</a>, ouvre-la, puis connecte ton compte Gmail.</>]
    : ["Je peux l'installer maintenant ?", <>Pas encore en un clic. Si tu sais te servir de Xcode, tu peux l&apos;assembler toi-même avec <a href={MAC_CODE_URL}>le mode d&apos;emploi</a>. Sinon, essaie la démo en attendant le téléchargement.</>],
  ["La démo, c'est l'app Mac ?", "Non, c'est un aperçu dans ton navigateur. L'idée est la même, la boîte est inventée, et l'écran est un peu différent de celui de l'app Mac."],
  ["Et sur mon téléphone ?", "Pli est sur Mac pour le moment."],
  ["Mes correspondants voient une différence ?", "Non. Ils reçoivent un e-mail envoyé depuis ton adresse Gmail, dans le même fil que d'habitude. Seule nuance : hors de Gmail, une réaction emoji arrive comme un petit e-mail."],
  ["Et si j'arrête ?", "Tu rouvres Gmail et tout est là : messages, libellés, brouillons. Quand tu te déconnectes, Pli demande à Google d'annuler son accès."],
  ["J'ai plusieurs adresses Gmail.", "Pli en ouvre une seule à la fois pour l'instant."],
  ["Et avec une autre adresse que Gmail ?", "Non. Pli ne lit que Gmail, y compris les adresses d'entreprise sous Google Workspace."],
  ["Ça marche sur quel Mac ?", "Avec macOS 14 ou plus récent. On ne l'a essayée que sur macOS 27 pour l'instant."],
]

const LINK = "font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4"

export default function Home() {
  return (
    <main id="contenu">
      <div className="relative bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <div className="absolute inset-0 overflow-hidden"><Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" /></div>
        <SiteHeader />
        <div className="relative mx-auto flow-root max-w-7xl edge-5 pt-7 md:edge-8 lg:pt-6">
          <h1 className="font-display text-[length:var(--text-split)] leading-[0.96] font-extrabold tracking-[-0.04em]">Gère ta boîte <br className="sm:hidden" />Gmail <br className="max-sm:hidden" />comme <br className="sm:hidden" />une app de <br className="sm:hidden" />messagerie.</h1>
          <div className="mt-6 grid grid-cols-[minmax(0,1fr)] gap-7 md:mt-8 lg:grid-cols-[minmax(0,1fr)_auto] lg:items-start lg:gap-14">
            <p className="max-w-[44ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty">
              <strong className="font-bold">Pli est une app Mac gratuite.</strong> Tu ouvres une personne, tous vos échanges s&apos;enchaînent en bulles, et tu réponds comme à un message.
            </p>
            <div>
              <Actions />
              <p className="mt-3 max-w-[46ch] font-medium text-pretty max-sm:text-center">{MAC_DOWNLOAD_URL ? "La démo s'ouvre dans ton navigateur, sans compte." : "Le téléchargement arrivera. En attendant, la démo donne un aperçu dans ton navigateur, sans compte."}</p>
            </div>
          </div>
          {/* La fenêtre dépasse sur la section suivante, comme une lettre qui sort de son enveloppe. */}
          <Image src={opening} priority sizes="(min-width: 1280px) 1216px, 100vw" alt="L'app Mac de Pli avec la boîte de démonstration : les dossiers à gauche, la liste des personnes au milieu et la discussion avec Léa, en bulles." className="relative mt-9 -mb-[var(--spacing-section)] w-full rounded-lg shadow-2xl shadow-[oklch(0.3_0.06_264/0.45)] sm:rounded-xl md:mt-12 md:rounded-2xl" />
        </div>
      </div>

      <section aria-labelledby="difference" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 pt-[calc(var(--spacing-section)*2)] pb-[var(--spacing-section)] md:edge-8">
          <Exchange id="difference" question="Ça change quoi ?" answer="Une personne, pas un fil.">
            Dans une boîte mail, l&apos;échange avec Karim est en morceaux, mélangé au reste. Dans Pli, il tient dans une seule discussion.
          </Exchange>
          <div className="mt-10 md:mt-12"><Fold /></div>
        </div>
      </section>

      <section aria-labelledby="tri" className="relative overflow-hidden bg-chat">
        <Lining seed="chat" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="tri" question="Et les newsletters ?" answer={<>Rangées à part, <br className="max-sm:hidden" />sans te déranger.</>}>
            Les personnes d&apos;un côté&nbsp;; les reçus, alertes et newsletters de l&apos;autre. La pastille du Dock ne compte que les personnes. Si Pli se trompe, un clic droit corrige.
          </Exchange>
          <div className="mt-10 grid grid-cols-[minmax(0,1fr)] gap-8 md:mt-14 md:grid-cols-[minmax(0,974fr)_minmax(0,2120fr)] md:gap-5">
            <Shot src={news} sizes="(min-width: 768px) 32vw, 100vw" alt="L'app Mac de Pli : le dossier Notifications, avec une newsletter, un colis, un billet de train et un relevé de banque." frame="max-md:aspect-square" image="object-left-top">Un dossier Notifications, sous celui des personnes.</Shot>
            <Shot src={mail} sizes="(min-width: 768px) 65vw, 140vw" alt="L'app Mac de Pli : une newsletter ouverte en grand dans une carte, avec sa photo et son titre." frame="max-md:aspect-[8/7]" image="object-[52%_50%]">Un e-mail mis en page s&apos;ouvre en grand, sans quitter la discussion.</Shot>
          </div>
        </div>
      </section>

      <section aria-labelledby="gestes" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="gestes" question="Je peux tout faire sans rouvrir Gmail ?" answer="Pour le quotidien, oui.">
            Tu écris, tu tries, tu cherches, tu préviens d&apos;une absence. Pour mettre un message en attente ou programmer un envoi, tu repasses par Gmail : Google ne l&apos;ouvre pas aux autres apps.
          </Exchange>
          <div className="mt-10 md:mt-14"><Gestures /></div>
        </div>
      </section>

      <section aria-labelledby="apparence" className="relative overflow-hidden bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="apparence" question="Je peux le mettre à mon goût ?" answer={<>Choisis, <br className="max-sm:hidden" />l&apos;image suit.</>}>Trois thèmes, trois listes, en clair ou en sombre. Chaque image est une vraie capture de l&apos;app Mac.</Exchange>
          <div className="mt-10 md:mt-12"><Taste /></div>
        </div>
      </section>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/70" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="donnees" question="Et mes e-mails, ils passent par où ?" answer={<>Gmail, puis ton Mac. <br />C&apos;est tout.</>} className="[&_h2]:text-sidebar-accent-foreground">L&apos;app parle directement à Google, sans serveur de Pli entre les deux.</Exchange>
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
          <p className="mt-12 max-w-[64ch] text-[1.0625rem] text-pretty">
            Pas de publicité, pas de mesure d&apos;audience, pas d&apos;intelligence artificielle qui passe derrière toi. Le code est public, <a href={REPO_URL} className={LINK}>va vérifier</a>, ou lis la <Link href="/confidentialite" className={LINK}>page confidentialité</Link>.
          </p>
        </div>
      </section>

      <section aria-labelledby="prix" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="prix" question="Combien ça coûte ?" answer={<>Rien. <br />L&apos;app est gratuite.</>}>Toutes les fonctions sont dedans, et le code est public sous licence <span className="whitespace-nowrap">AGPL-3.0&nbsp;:</span> tu peux le lire, le modifier et le partager.</Exchange>
          <div className={cn("mt-10 grid grid-cols-[minmax(0,1fr)] gap-10 border-t-2 border-dashed border-primary/30 pt-9 text-[1.0625rem] md:mt-14 md:gap-14", !MAC_DOWNLOAD_URL && "md:grid-cols-2")}>
            <Points title="Ce qu'il te faut" items={NEEDS} />
            {MAC_DOWNLOAD_URL ? null : <Points title="Où on en est" items={STATE} />}
          </div>
        </div>
      </section>

      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-7xl edge-5 pt-[var(--spacing-section)] md:edge-8"><Answers id="questions" title="Questions" items={ANSWERS} /></div>
      </div>

      <TryDemo />
    </main>
  )
}

function Shot({ src, sizes, alt, frame, image, children }: { src: typeof mail; sizes: string; alt: string; /** Cadrage au téléphone. */ frame: string; image: string; children: string }) {
  return (
    <figure className="min-w-0">
      <div className={cn("overflow-hidden rounded-xl shadow-2xl shadow-[oklch(0.3_0.06_264/0.25)] md:rounded-2xl", frame)}><Image src={src} sizes={sizes} alt={alt} className={cn("size-full object-cover", image)} /></div>
      <figcaption className="mt-4 text-[1.0625rem] font-medium text-pretty">{children}</figcaption>
    </figure>
  )
}

function Points({ title, items }: { title: string; items: string[] }) {
  return (
    <div>
      <h3 className="font-display text-2xl font-extrabold tracking-tight">{title}</h3>
      <ul className="mt-3 flex max-w-[56ch] list-disc flex-col gap-2 pl-5 text-pretty marker:text-primary/60">{items.map((item) => <li key={item}>{item}</li>)}</ul>
    </div>
  )
}
