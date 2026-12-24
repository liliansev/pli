import type { Metadata } from "next"
import { Lining } from "@/components/mail/lining"
import { Answers } from "@/components/site/answers"
import { SiteHeader } from "@/components/site/frame"
import { OfferSheet } from "@/components/site/offer-sheet"
import { TryDemo } from "@/components/site/try-demo"
import { OFFERS_SUMMARY } from "@/lib/offers"
import { GUIDE_URL, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = {
  title: `Tarifs · ${SITE_NAME}`,
  description: "Gratuit si tu l'installes, 6 € par mois si on l'héberge (pas encore ouvert), 490 € HT une fois pour une entreprise. Les trois offres, comparées ligne par ligne.",
  alternates: { canonical: "/tarifs" },
}

const ANSWERS: [string, React.ReactNode][] = [
  ["Libre, c'est vraiment gratuit ?", <>Oui, avec toutes les fonctions. Il te faut un ordinateur ou un serveur pour le faire tourner, et une clé Google, gratuite à créer. <a href={GUIDE_URL}>Le guide</a> prend une dizaine de minutes.</>],
  ["Il y a un piège avec Libre ?", "Une contrainte, et elle vient de Google : avec une adresse en @gmail.com, tu dois te reconnecter tous les 7 jours. Avec une adresse Google Workspace, un réglage du guide l'évite."],
  ["Quand ouvre l'offre Hébergé ?", <>Quand Google aura validé l&apos;application. On n&apos;a pas de date à te donner. Tu peux <a href={`${REPO_URL}/issues/1`}>suivre l&apos;ouverture sur GitHub</a>. Rien n&apos;est facturé d&apos;ici là.</>],
  ["Et si j'arrête de payer ?", "Tu rouvres Gmail : tes messages, tes libellés et tes brouillons n'en sont jamais partis. Tu peux aussi passer à Libre, c'est le même Pli."],
  ["Il faut quoi pour l'offre Équipe ?", "Google Workspace, et un serveur avec une adresse en https. On règle le projet Google et on installe Pli dessus. Comme il est réservé à ton domaine, Google n'a rien à valider. Les mises à jour sont incluses pendant un an. Ensuite, Pli continue de tourner et son code reste libre."],
  ["Et l'app Mac ?", "Elle est gratuite. C'est une première version, dont le code est public comme le reste, et elle se passe de serveur."],
]

export default function Pricing() {
  return (
    <main id="contenu">
      <div className="relative overflow-hidden bg-signal text-signal-foreground selection:bg-signal-foreground selection:text-signal">
        <Lining seed="pli" className="bg-[oklch(0.74_0.16_84/0.5)]" />
        <SiteHeader current="/tarifs" />
        <div className="relative mx-auto max-w-6xl edge-5 pt-10 pb-36 md:edge-8 md:pt-12">
          <h1 className="font-display text-[length:var(--text-hero)] leading-[0.98] font-extrabold tracking-[-0.035em] text-balance">Gratuit chez toi. <br />6 € par mois chez nous.</h1>
          <p className="mt-6 max-w-[48ch] text-[length:var(--text-lead)] leading-normal font-medium text-pretty md:mt-8">{OFFERS_SUMMARY}</p>
        </div>
      </div>
      <div className="relative bg-chat">
        <Lining seed="tarifs" />
        <div className="relative mx-auto flow-root max-w-6xl edge-5 md:edge-8">
          <div className="-mt-24 pb-[var(--spacing-section)]"><OfferSheet compare heading="h2" /></div>
          <Answers title="Questions sur les tarifs" items={ANSWERS} />
        </div>
      </div>
      <TryDemo />
    </main>
  )
}
