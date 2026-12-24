import type { Metadata } from "next"
import { Lining } from "@/components/mail/lining"
import { Answers } from "@/components/site/answers"
import { SiteHeader } from "@/components/site/frame"
import { OfferTable } from "@/components/site/offer-table"
import { Pricing } from "@/components/site/pricing"
import { TryDemo } from "@/components/site/try-demo"
import { euros, HOSTED, OFFERS_SUMMARY } from "@/lib/offers"
import { GUIDE_URL, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = {
  title: `Tarifs · ${SITE_NAME}`,
  description: `Gratuit si tu l'installes, ${euros(HOSTED.month)} par mois et par compte si on l'héberge (pas encore ouvert), 490 € HT une fois pour une entreprise. Les trois offres, comparées ligne par ligne.`,
  alternates: { canonical: "/tarifs" },
}

const ANSWERS: [string, React.ReactNode][] = [
  ["Libre, c'est vraiment gratuit ?", <>Oui, avec toutes les fonctions. Il te faut un ordinateur ou un serveur pour le faire tourner, et une clé Google, gratuite à créer. <a href={GUIDE_URL}>Le guide</a> prend une dizaine de minutes.</>],
  ["Il y a un piège avec Libre ?", "Une contrainte, et elle vient de Google : avec une adresse en @gmail.com, tu dois te reconnecter tous les 7 jours. Avec une adresse Google Workspace, un réglage du guide l'évite."],
  ["J'ai plusieurs adresses Gmail.", <>Tu paies {euros(HOSTED.month)} par mois pour chaque adresse connectée. Aujourd&apos;hui, Pli en affiche une seule à la fois.</>],
  ["Quand ouvre l'offre Hébergé ?", <>Quand Google aura validé l&apos;application. On n&apos;a pas de date à te donner. Tu peux <a href={`${REPO_URL}/issues/1`}>suivre l&apos;ouverture sur GitHub</a>. Rien n&apos;est facturé d&apos;ici là.</>],
  ["Et si j'arrête de payer ?", "Tu rouvres Gmail : tes messages, tes libellés et tes brouillons n'en sont jamais partis. Tu peux aussi passer à Libre, c'est le même Pli."],
  ["Il faut quoi pour l'offre Équipe ?", "Google Workspace, et un serveur avec une adresse en https. On règle le projet Google et on installe Pli dessus. Comme il est réservé à ton domaine, Google n'a rien à valider. Les mises à jour sont incluses pendant un an. Ensuite, Pli continue de tourner et son code reste libre."],
]

export default function PricingPage() {
  return (
    <main id="contenu" className="bg-background">
      <div className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
        <SiteHeader />
        <div className="relative mx-auto max-w-7xl edge-5 pt-8 pb-14 md:edge-8 md:pb-20">
          <h1 className="font-display text-[length:var(--text-hero)] leading-[0.98] font-extrabold tracking-[-0.035em] text-balance">Gratuit chez toi. <br />{euros(HOSTED.month)} par mois chez nous.</h1>
          <p className="mt-6 max-w-[48ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty md:mt-8">Par compte Gmail connecté. {OFFERS_SUMMARY}</p>
        </div>
      </div>
      <div className="mx-auto max-w-7xl edge-5 pt-10 pb-[var(--spacing-section)] md:edge-8 md:pt-16">
        <Pricing />
        <h2 className="mt-[var(--spacing-section)] mb-8 font-display text-[length:var(--text-answer)] leading-[1.02] font-extrabold tracking-[-0.03em] text-balance md:mb-12">Ligne par ligne.</h2>
        <OfferTable />
      </div>
      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto max-w-7xl edge-5 pt-[var(--spacing-section)] md:edge-8"><Answers title="Questions sur les tarifs" items={ANSWERS} /></div>
      </div>
      <TryDemo />
    </main>
  )
}
