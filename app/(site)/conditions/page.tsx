import type { Metadata } from "next"
import { Letter } from "@/components/site/letter"
import { CONTACT_LABEL, CONTACT_URL, MAC_DOWNLOAD_URL, PUBLISHER, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Conditions · ${SITE_NAME}`, description: "Les règles d'utilisation de Pli, dans le navigateur et sur Mac : suppressions, tarifs, licence et garanties.", alternates: { canonical: "/conditions" } }

export default function Terms() {
  return (
    <Letter title="Conditions d'utilisation" date="25 décembre 2026" intro={`${SITE_NAME} est une app Mac pour ta boîte Gmail. En l'utilisant, tu acceptes ce qui suit.`}>
      <h2>Ce que fait l&apos;app</h2>
      <p>{SITE_NAME} affiche ta boîte Gmail et exécute les actions que tu demandes : envoyer, trier, supprimer. Il te faut un compte Google, dont les propres conditions continuent de s&apos;appliquer.</p>

      <h2>Ce que tu t&apos;engages à respecter</h2>
      <ul>
        <li>Connecter une boîte qui t&apos;appartient ou que tu as le droit d&apos;utiliser.</li>
        <li>Ne pas envoyer de courrier indésirable, trompeur ou illégal.</li>
        <li>Ne pas chercher à contourner les limites de Google.</li>
      </ul>

      <h2>Suppressions</h2>
      <p>Un message supprimé définitivement ne peut pas être récupéré, ni par toi ni par nous. {SITE_NAME} te demande toujours confirmation avant.</p>

      <h2>Prix</h2>
      <p>L&apos;app Mac est gratuite.</p>

      <h2>Une première version</h2>
      <p>{MAC_DOWNLOAD_URL ? "" : "L'app n'est pas encore à télécharger : pour l'ouvrir, il faut assembler le code soi-même. "}Les essais avec un vrai compte Gmail viennent de commencer : elle peut contenir des erreurs.</p>

      <h2>La démo</h2>
      <p>La démo du site est un aperçu dans le navigateur, avec une boîte inventée. Elle est un peu différente de l&apos;app Mac et n&apos;envoie aucun e-mail.</p>

      <h2>Licence</h2>
      <p>Le code est distribué sous <a href={REPO_URL}>licence AGPL-3.0</a>. Tu peux l&apos;utiliser, le modifier et le partager. Si tu proposes une version modifiée en ligne, tu dois en publier le code.</p>

      <h2>Garanties</h2>
      <p>{SITE_NAME} est fourni en l&apos;état. Il dépend de Gmail : si Google est indisponible ou change ses règles, une partie de l&apos;app peut s&apos;arrêter. Tes messages restent dans Gmail quoi qu&apos;il arrive.</p>

      <h2>{PUBLISHER ? "Éditeur et contact" : "Contact"}</h2>
      {PUBLISHER ? <p>{SITE_NAME} est proposé par {PUBLISHER}.</p> : null}
      <p><a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
