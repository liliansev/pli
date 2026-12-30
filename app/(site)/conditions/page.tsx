import type { Metadata } from "next"
import { Letter } from "@/components/site/letter"
import { BUY_URL, FIXES, MACS, NEWS, PRICE, REFUND, RENEWAL } from "@/lib/offer"
import { CONTACT_LABEL, CONTACT_URL, HOST, PUBLISHER, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Conditions · ${SITE_NAME}`, description: "Les règles d'utilisation de Pli : suppressions, prix, licence et garanties.", alternates: { canonical: "/conditions" } }

export default function Terms() {
  return (
    <Letter title="Conditions d'utilisation" date="30 décembre 2026" intro={`${SITE_NAME} 2 pour Mac te permet de gérer ta boîte Gmail. En utilisant l’app, tu acceptes ce qui suit.`}>
      <h2>Ce que fait l&apos;app</h2>
      <p>{SITE_NAME} affiche ta boîte Gmail et exécute les actions que tu demandes : envoyer, trier, supprimer. Pour utiliser ta propre boîte, il te faut un compte Google. Les conditions de Google continuent de s’appliquer.</p>

      <h2>Ce que tu t&apos;engages à respecter</h2>
      <ul>
        <li>Connecter une boîte qui t&apos;appartient ou que tu as le droit d&apos;utiliser.</li>
        <li>Ne pas envoyer de courrier indésirable, trompeur ou illégal.</li>
        <li>Ne pas chercher à contourner les limites de Google.</li>
      </ul>

      <h2>Suppressions</h2>
      <p>Un message supprimé définitivement ne peut pas être récupéré, ni par toi ni par nous. {SITE_NAME} te demande toujours confirmation avant.</p>

      <h2>Prix</h2>
      <p>{BUY_URL ? "" : "L'app Mac n'est pas encore en vente. Voici l'offre prévue. Les conditions de vente complètes seront publiées avant l'ouverture. "}Une licence coûte {PRICE}, taxes comprises, payés une seule fois. Elle vaut pour une personne, sur {MACS}.</p>
      <ul>
        <li>Les nouveautés sont comprises pendant {NEWS}. Ensuite, ta version continue de marcher sans limite de durée. Reprendre {NEWS} de nouveautés coûte {RENEWAL}, seulement si tu le demandes.</li>
        <li>Les corrections de sécurité, et celles qu&apos;un changement chez Google rend nécessaires, sont gratuites pendant au moins {FIXES} après l&apos;achat.</li>
        <li>Tu peux être remboursé pendant {REFUND}.</li>
      </ul>

      <h2>Une app en cours d’essai</h2>
      <p>{BUY_URL ? "" : "Tu peux assembler Pli avec Xcode et essayer la boîte de démonstration. "}Pour connecter ta boîte pendant les essais, ton adresse doit figurer sur la liste des testeurs du projet Google. L’app peut encore contenir des erreurs.</p>

      <h2>Licence</h2>
      <p>Le code est distribué sous <a href={REPO_URL}>licence AGPL-3.0</a>. Tu peux l&apos;utiliser, le modifier et le partager, sans acheter de licence. Tu assembles alors l&apos;app toi-même. Si tu proposes une version modifiée en ligne, tu dois en publier le code.</p>

      <h2>Garanties</h2>
      <p>Le code public est fourni en l&apos;état. {SITE_NAME} dépend de Gmail : si Google est indisponible, change ses règles ou retire son accès à {SITE_NAME}, tout ou partie de l&apos;app peut s&apos;arrêter. Une interruption de Pli n’efface pas tes messages dans Gmail.</p>

      <h2 id="mentions" className="scroll-mt-6">{PUBLISHER ? "Mentions légales et contact" : "Contact"}</h2>
      {PUBLISHER ? <p>{SITE_NAME} et ce site sont édités par {PUBLISHER}, responsable de la publication.</p> : null}
      {HOST ? <p>Le site est hébergé par {HOST}.</p> : null}
      <p>Une question ? <a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
