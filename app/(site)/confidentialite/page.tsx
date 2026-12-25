import type { Metadata } from "next"
import { Letter } from "@/components/site/letter"
import { CONTACT_LABEL, CONTACT_URL, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Confidentialité · ${SITE_NAME}`, description: "Ce que Pli lit dans ta boîte Gmail, par où passent tes messages et ce qui reste sur ton appareil, dans le navigateur comme dans l'app Mac.", alternates: { canonical: "/confidentialite" } }

export default function Privacy() {
  return (
    <Letter title="Confidentialité" date="24 décembre 2026" intro={`${SITE_NAME} lit ta boîte Gmail pour te l'afficher. Tes messages ne sont enregistrés sur aucun serveur de ${SITE_NAME}, ni vendus, ni partagés.`}>
      <h2>À quoi {SITE_NAME} accède</h2>
      <p>Quand tu connectes Gmail, Google te demande d&apos;autoriser deux choses :</p>
      <ul>
        <li><strong>lire, écrire, envoyer et supprimer tes e-mails</strong>, pour afficher les discussions, répondre, trier et vider la corbeille ;</li>
        <li><strong>gérer tes réglages Gmail de base</strong>, pour la signature, la réponse d&apos;absence et les filtres.</li>
      </ul>
      <p>{SITE_NAME} reçoit aussi ton nom et ton adresse. Il n&apos;agit que sur une action de ta part, à une exception près : ouvrir une discussion marque ses messages comme lus.</p>

      <h2>Où passent tes messages</h2>
      <p>Dans le navigateur, ils viennent de Gmail, traversent le serveur de {SITE_NAME} qui les met en forme, et arrivent sur ton écran. Le serveur n&apos;a pas de base de données. Il ne conserve ni le contenu, ni les adresses, ni les pièces jointes. En cas d&apos;erreur, son journal technique garde le message d&apos;erreur de Google.</p>

      <h2>Ce qui reste dans ton navigateur</h2>
      <ul>
        <li>Une copie des messages déjà affichés, pour ne pas les redemander à Google. Elle est effacée quand tu te déconnectes.</li>
        <li>Les réponses commencées dans une discussion, effacées elles aussi à la déconnexion.</li>
        <li>Tes préférences d&apos;affichage et tes vues, avec les noms ou les mots que tu y as mis. Elles restent sur cet appareil après une déconnexion, pour que tu les retrouves.</li>
        <li>Deux cookies chiffrés : ta session et l&apos;accès donné par Google. Ils servent à te garder connecté, au plus huit semaines.</li>
      </ul>
      <p>Il n&apos;y a ni publicité, ni mesure d&apos;audience, ni cookie d&apos;un autre site.</p>

      <h2>L&apos;app Mac</h2>
      <p>L&apos;app Mac demande les mêmes autorisations, mais elle parle directement à Gmail : tes messages et ton accès ne passent par aucun serveur de {SITE_NAME}. Voici ce qu&apos;elle garde sur ton Mac :</p>
      <ul>
        <li>l&apos;accès donné par Google, rangé dans le Trousseau de macOS ;</li>
        <li>une copie des messages récents, pour s&apos;ouvrir vite et rester lisible sans réseau ;</li>
        <li>les réponses commencées et tes préférences d&apos;affichage.</li>
      </ul>
      <p>Quand tu te déconnectes, l&apos;accès, la copie et les réponses commencées sont effacés. L&apos;app demande aussi à Google d&apos;annuler l&apos;autorisation, si ton Mac est en ligne. Si l&apos;accès expire tout seul, la copie reste sur ton Mac.</p>

      <h2>Images dans les e-mails</h2>
      <p>Afficher une image distante indique à l&apos;expéditeur que tu as ouvert son message. Tu peux les bloquer dans les réglages.</p>

      <h2>Règles de Google</h2>
      <p>L&apos;utilisation et le transfert des informations reçues des API Google respectent les <a href="https://developers.google.com/terms/api-services-user-data-policy">règles sur les données utilisateur des services d&apos;API Google</a>, y compris leurs exigences d&apos;utilisation limitée. Ces données ne servent ni à la publicité, ni à entraîner des modèles d&apos;intelligence artificielle, et personne ne les lit.</p>

      <h2>Retirer l&apos;accès</h2>
      <p>Déconnecte-toi depuis les réglages, puis retire {SITE_NAME} dans la page <a href="https://myaccount.google.com/connections">Applications connectées</a> de ton compte Google. L&apos;app Mac fait la demande à Google pour toi ; cette page te permet de le vérifier. Tes messages ne bougent pas : ils sont chez Gmail.</p>

      <h2>Version installée par quelqu&apos;un d&apos;autre</h2>
      <p>{SITE_NAME} est un logiciel libre : chacun peut l&apos;installer et le modifier. Cette page décrit <a href={REPO_URL}>le code d&apos;origine</a>. Si tu utilises une autre installation, adresse-toi à qui la gère.</p>

      <h2>Une question</h2>
      <p><a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
