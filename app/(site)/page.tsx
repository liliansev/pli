import type { Metadata } from "next"
import Image from "next/image"
import Link from "next/link"
import { ArrowRightIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { Answers } from "@/components/site/answers"
import { DemoButton } from "@/components/site/demo-button"
import { Exchange } from "@/components/site/exchange"
import { Fold } from "@/components/site/fold"
import { SiteHeader } from "@/components/site/frame"
import { Gestures } from "@/components/site/gestures"
import { Pricing } from "@/components/site/pricing"
import { TryDemo } from "@/components/site/try-demo"
import { Button } from "@/components/ui/button"
import { euros, HOSTED, OFFERS_SUMMARY } from "@/lib/offers"
import { GUIDE_URL, MAC_CODE_URL, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"
import mac from "@/public/apercu-mac.webp"
import desk from "@/public/apercu-ordinateur.webp"
import phone from "@/public/apercu-telephone.webp"

export const metadata: Metadata = {
  title: `${SITE_NAME} · Gmail comme une app de messagerie`,
  description: `Gère ta boîte Gmail comme une app de messagerie : tu ouvres une personne, et tous vos échanges s'enchaînent en bulles. Gratuit à installer, démo sans compte.`,
  alternates: { canonical: "/" },
}

const ROUTE: [string, string][] = [
  ["Gmail", "Il garde tes messages, comme avant. Pli ne les déplace pas."],
  ["Le serveur de Pli", "Il les met en forme au passage, sans les enregistrer. Il n'a même pas de base de données."],
  ["Ton navigateur", "Il garde une copie de ce que tu as ouvert, pour aller vite. Elle s'efface quand tu te déconnectes."],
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
  ["J'ai plusieurs adresses Gmail.", <>Chaque adresse connectée compte pour un compte, à {euros(HOSTED.month)} par mois. Aujourd&apos;hui, Pli en affiche une seule à la fois.</>],
  ["Ça marche sur mon téléphone ?", "Oui, dans le navigateur, et tu peux l'ajouter à l'écran d'accueil. Il n'y a pas d'app à télécharger dans un store."],
  ["Et avec une autre adresse que Gmail ?", "Non. Pli ne lit que Gmail, y compris les adresses d'entreprise sous Google Workspace."],
]

export default function Home() {
  return (
    <main id="contenu">
      <div className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
        <SiteHeader />
        <div className="relative mx-auto grid max-w-7xl grid-cols-[minmax(0,1fr)] gap-10 edge-5 pt-8 pb-16 md:edge-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] lg:items-center lg:gap-14 lg:pt-6 lg:pb-24">
          <div>
            <h1 className="font-display text-[length:var(--text-split)] leading-[0.96] font-extrabold tracking-[-0.04em]">Gère ta boîte <br className="sm:max-lg:hidden" />Gmail comme <br />une app de <br className="sm:max-lg:hidden" />messagerie.</h1>
            <p className="mt-6 max-w-[36ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty md:mt-8">
              Tu ouvres une personne, pas un fil. Tous vos échanges sont là, en bulles, et tu réponds comme à un message.
            </p>
            <div className="mt-8 flex flex-col gap-2.5 sm:flex-row">
              <DemoButton className="h-14 rounded-2xl bg-signal-foreground px-7 text-lg font-semibold text-signal hover:bg-signal-foreground/90" />
              <Button asChild variant="outline" className="h-14 rounded-2xl border-signal-foreground/70 bg-transparent px-6 text-lg font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground">
                <a href="#tarifs">Voir les tarifs</a>
              </Button>
            </div>
            <p className="mt-4 font-medium max-sm:text-center">La démo s&apos;ouvre sans compte.</p>
          </div>
          <Fold />
        </div>
      </div>

      <section aria-labelledby="gestes" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="gestes" question="Je peux tout faire sans rouvrir Gmail ?" answer="Pour le quotidien, oui.">
            Tu écris, tu tries, tu cherches, tu préviens d&apos;une absence. Pour mettre un message en attente ou programmer un envoi, tu repasses par Gmail : Google ne l&apos;ouvre pas aux autres apps.
          </Exchange>
          <div className="mt-10 md:mt-14"><Gestures /></div>
        </div>
      </section>

      <section aria-labelledby="ecrans" className="relative overflow-hidden bg-chat">
        <Lining seed="chat" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="ecrans" question="Montre-moi en vrai." answer={<>Sur ton ordinateur <br className="max-sm:hidden" />et sur ton téléphone.</>} />
          <figure className="mt-10 md:mt-14">
            <div className="flex flex-col items-center gap-6 md:flex-row md:items-stretch md:gap-[2.5%]">
              <Image src={desk} sizes="(min-width: 1280px) 930px, (min-width: 768px) 74vw, 100vw" alt="Pli sur ordinateur : les dossiers, la liste des personnes et la discussion avec Karim, ouverte en bulles." className="min-w-0 rounded-xl shadow-2xl shadow-[oklch(0.3_0.06_264/0.25)] md:flex-[1.6] md:rounded-2xl" />
              <Image src={phone} sizes="(min-width: 768px) 24vw, 72vw" alt="La même discussion sur téléphone, en plein écran et en sombre." className="w-[72%] max-w-72 min-w-0 rounded-[2rem] shadow-2xl shadow-[oklch(0.3_0.06_264/0.4)] max-md:-order-1 md:w-auto md:max-w-none md:flex-[0.46] md:rounded-[clamp(1rem,2.4vw,2rem)]" />
            </div>
            <figcaption className="mt-5 text-[0.9375rem] text-muted-foreground max-md:text-center">La boîte de démonstration, dans un navigateur : en clair sur ordinateur, en sombre sur téléphone.</figcaption>
          </figure>

          <article aria-labelledby="mac" className="relative isolate mt-14 grid grid-cols-[minmax(0,1fr)] overflow-hidden rounded-[2rem] bg-background shadow-bubble md:mt-20 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)]">
            <div className="flex flex-col items-start p-6 sm:p-9 lg:py-12">
              <h3 id="mac" className="scroll-mt-10 font-display text-[length:var(--text-question)] leading-[1.05] font-extrabold tracking-[-0.025em] text-balance">Et une vraie app Mac, en première version.</h3>
              <p className="mt-4 max-w-[44ch] text-[1.0625rem] text-pretty">Gratuite. Elle parle à Gmail directement, sans passer par un serveur de Pli, et range l&apos;accès dans le Trousseau de ton Mac. Avec les notifications, les raccourcis clavier et des fenêtres à part.</p>
              <ul className="mt-6 flex list-disc flex-col gap-1.5 border-t-2 border-dashed border-primary/30 pt-6 pl-5 text-[1.0625rem] text-pretty marker:text-primary/60">
                {MAC_LIMITS.map((limit) => <li key={limit}>{limit}</li>)}
              </ul>
              <Button asChild variant="outline" className="mt-7 h-12 rounded-xl px-6 text-base font-semibold max-sm:w-full max-sm:px-3"><a href={MAC_CODE_URL}>Voir le code de l&apos;app Mac</a></Button>
            </div>
            <div className="relative min-h-80 max-lg:aspect-[23/22] max-lg:border-t lg:border-l">
              <Image src={mac} fill sizes="(min-width: 1024px) 1100px, 175vw" alt="L'app Mac de Pli avec la boîte de démonstration, ouverte sur la discussion avec Léa. La moitié gauche est en clair, la moitié droite en sombre." className="object-cover object-right" />
            </div>
          </article>
        </div>
      </section>

      <section aria-labelledby="donnees" className="relative bg-sidebar text-sidebar-foreground selection:bg-signal selection:text-signal-foreground">
        <Lining seed="donnees" className="bg-sidebar-accent/70" />
        <div className="relative mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="donnees" question="Et mes e-mails, qui les lit ?" answer={<>Toi, et personne <br className="max-sm:hidden" />d&apos;autre.</>} className="[&_h2]:text-sidebar-accent-foreground">Voici leur trajet, en entier.</Exchange>
          <ol className="mt-10 grid gap-8 md:mt-14 md:grid-cols-3 md:gap-0">
            {ROUTE.map(([place, text], i) => (
              <li key={place} className="relative pl-9 md:pt-10 md:pr-10 md:pl-0">
                <span aria-hidden className={cn("absolute top-1.5 left-0 size-5 rounded-full border-4 border-sidebar-primary md:top-0", i === 1 ? "bg-sidebar" : "bg-sidebar-primary")} />
                {i < 2 ? <span aria-hidden className="absolute top-8 bottom-[-1.75rem] left-[8px] w-1 rounded-full bg-sidebar-primary/45 md:top-[8px] md:right-1.5 md:bottom-auto md:left-6.5 md:h-1 md:w-auto" /> : null}
                <h3 className="font-display text-2xl font-extrabold tracking-tight text-sidebar-accent-foreground">{place}</h3>
                <p className="mt-2 max-w-[34ch] text-[1.0625rem] text-pretty">{text}</p>
              </li>
            ))}
          </ol>
          <p className="mt-12 max-w-[64ch] text-[1.0625rem] text-pretty">
            Pas de publicité, pas de mesure d&apos;audience, pas d&apos;intelligence artificielle qui passe derrière toi. Le code est public, <a href={REPO_URL} className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">va vérifier</a>, ou lis la <Link href="/confidentialite" className="font-semibold text-sidebar-accent-foreground underline decoration-sidebar-primary decoration-2 underline-offset-4">page confidentialité</Link>.
          </p>
        </div>
      </section>

      <section aria-labelledby="tarifs" className="bg-background">
        <div className="mx-auto max-w-7xl edge-5 py-[var(--spacing-section)] md:edge-8">
          <Exchange id="tarifs" question="Combien ça coûte ?" answer={<>{euros(HOSTED.month)} par mois et par compte. <br />Gratuit si tu l&apos;installes.</>}>{OFFERS_SUMMARY}</Exchange>
          <div className="mt-10 md:mt-14"><Pricing /></div>
          <Link href="/tarifs" className="group mt-7 flex min-h-11 w-fit items-center gap-2 rounded-lg text-[1.0625rem] font-bold underline decoration-2 underline-offset-4">Comparer les offres ligne par ligne <ArrowRightIcon aria-hidden className="size-5 shrink-0 transition-transform group-hover:translate-x-1" /></Link>
        </div>
      </section>

      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-7xl edge-5 pt-[var(--spacing-section)] md:edge-8"><Answers title="Autres questions" items={ANSWERS} /></div>
      </div>

      <TryDemo />
    </main>
  )
}
