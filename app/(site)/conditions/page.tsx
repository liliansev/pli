import type { Metadata } from "next"
import Link from "next/link"
import { Letter } from "@/components/site/letter"
import { OFFERS } from "@/lib/offers"
import { CONTACT_LABEL, CONTACT_URL, PUBLISHER, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Conditions · ${SITE_NAME}`, description: "Les règles d'utilisation de Pli, dans le navigateur et sur Mac : suppressions, tarifs, licence et garanties.", alternates: { canonical: "/conditions" } }

export default function Terms() {
  return (
    <Letter title="Conditions d'utilisation" date="24 décembre 2026" intro={`${SITE_NAME} est un client pour ta boîte Gmail. En l'utilisant, tu acceptes ce qui suit.`}>
      <h2>Le service</h2>
      <p>{SITE_NAME} affiche ta boîte Gmail et exécute les actions que tu demandes : envoyer, trier, supprimer. Il te faut un compte Google, dont les propres conditions continuent de s&apos;appliquer.</p>

      <h2>Ce que tu t&apos;engages à respecter</h2>
      <ul>
        <li>Connecter une boîte qui t&apos;appartient ou que tu as le droit d&apos;utiliser.</li>
        <li>Ne pas envoyer de courrier indésirable, trompeur ou illégal.</li>
        <li>Ne pas chercher à contourner les limites de Google.</li>
      </ul>

      <h2>Suppressions</h2>
      <p>Un message supprimé définitivement ne peut pas être récupéré, ni par toi ni par nous. {SITE_NAME} te demande toujours confirmation avant.</p>

      <h2>Tarifs</h2>
      <ul>
        {OFFERS.map((o) => <li key={o.id}><strong>{o.name}</strong> : {o.price} {o.unit}. {o.note}.{o.closed ? ` ${o.closed.label} : ${o.closed.reason.toLowerCase().replace("google", "Google")}` : ""}</li>)}
      </ul>
      <p>L&apos;offre Équipe comprend un an de mises à jour à partir de l&apos;installation. Ensuite, {SITE_NAME} continue de tourner sur ton serveur et son code reste libre.</p>
      <p>Le détail est sur <Link href="/tarifs">la page Tarifs</Link>. Rien n&apos;est facturé tant que l&apos;offre hébergée n&apos;est pas ouverte. Ses conditions de vente seront présentées avant tout paiement.</p>

      <h2>L&apos;app Mac</h2>
      <p>C&apos;est une première version, proposée sous forme de code à assembler soi-même. Les essais avec un vrai compte Gmail viennent de commencer : elle peut contenir des erreurs. Elle est gratuite, et les règles de cette page s&apos;y appliquent aussi.</p>

      <h2>Licence</h2>
      <p>Le code est distribué sous <a href={REPO_URL}>licence AGPL-3.0</a>. Tu peux l&apos;utiliser, le modifier et le partager. Si tu proposes une version modifiée en ligne, tu dois en publier le code.</p>

      <h2>Garanties</h2>
      <p>{SITE_NAME} est fourni en l&apos;état. Il dépend de Gmail : si Google est indisponible ou change ses règles, une partie du service peut s&apos;arrêter. Tes messages restent dans Gmail quoi qu&apos;il arrive.</p>

      <h2>{PUBLISHER ? "Éditeur et contact" : "Contact"}</h2>
      {PUBLISHER ? <p>Cette installation de {SITE_NAME} est proposée par {PUBLISHER}.</p> : null}
      <p><a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
