import type { Metadata } from "next"
import { Letter } from "@/components/site/letter"
import { CONTACT_LABEL, CONTACT_URL, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Confidentialité · ${SITE_NAME}`, description: "Ce que l'app Mac de Pli lit dans ta boîte Gmail, par où passent tes messages et ce qui reste sur ton Mac.", alternates: { canonical: "/confidentialite" } }

export default function Privacy() {
  return (
    <Letter title="Confidentialité" date="28 décembre 2026" intro={`${SITE_NAME} lit ta boîte Gmail pour te l'afficher. Tes messages ne sont enregistrés sur aucun serveur de ${SITE_NAME}, ni vendus, ni partagés.`}>
      <h2>À quoi {SITE_NAME} accède</h2>
      <p>Quand tu connectes Gmail, Google te demande d&apos;autoriser deux choses :</p>
      <ul>
        <li><strong>lire, écrire, envoyer et supprimer tes e&#x2060;-&#x2060;mails</strong>, pour afficher les discussions, répondre, trier et vider la corbeille ;</li>
        <li><strong>gérer tes réglages Gmail de base</strong>, pour la signature, la réponse d&apos;absence et les filtres.</li>
      </ul>
      <p>{SITE_NAME} lit aussi ton nom et ton adresse. Il n&apos;agit que sur une action de ta part, à une exception près : ouvrir une discussion marque ses messages comme lus.</p>

      <h2>Où passent tes messages</h2>
      <p>L&apos;app Mac parle directement à Google : tes messages et ton accès ne passent par aucun serveur de {SITE_NAME}. Il n&apos;y a ni publicité, ni mesure d&apos;audience. Aucune intelligence artificielle ne lit tes e&#x2060;-&#x2060;mails.</p>
      <p>«&nbsp;Copier pour mon IA&nbsp;» place une tâche et l&apos;échange d&apos;où elle vient dans le presse-papiers de ton Mac, sans les adresses de l&apos;en-tête ni les signatures. {SITE_NAME} n&apos;envoie rien : c&apos;est toi qui colles le texte où tu veux, et le service que tu choisis a ses propres règles.</p>

      <h2>Ce qui reste sur ton Mac</h2>
      <ul>
        <li>L&apos;accès donné par Google, rangé dans le Trousseau de macOS.</li>
        <li>Une copie de tes messages, pour s&apos;ouvrir vite et rester lisible sans réseau. {SITE_NAME} télécharge d&apos;avance les trois derniers mois. Tu choisis cette durée dans les réglages. La copie n&apos;entre pas dans les sauvegardes Time Machine.</li>
        <li>Les réponses commencées, et les expéditeurs pour qui tu as fait un choix : personnes ou notifications, images affichées ou non.</li>
        <li>Tes choses à faire, avec leur date, et tes vues, c&apos;est-à-dire les filtres que tu gardes.</li>
        <li>Tes chiffres, montrés sur l&apos;Accueil : combien d&apos;e&#x2060;-&#x2060;mails reçus, traités et envoyés, quand, et le temps passé à trier. Ni noms, ni sujets. Tu peux remettre la semaine à zéro, ou tout couper dans les réglages.</li>
        <li>Les logos des entreprises qui t&apos;écrivent.</li>
        <li>Tes préférences d&apos;affichage, dont la photo de fond si tu en choisis une.</li>
        <li>Les pièces jointes que tu ouvres, dans le dossier temporaire de l&apos;app.</li>
      </ul>
      <p>Quand tu te déconnectes, l&apos;accès, la copie des messages, les pièces jointes ouvertes, les réponses commencées, les choix par expéditeur, tes choses à faire, tes vues, tes chiffres et les logos sont effacés. Tes préférences d&apos;affichage restent. Si l&apos;accès expire tout seul, la copie des messages et les pièces jointes ouvertes restent aussi.</p>

      <h2>L&apos;app Rappels d&apos;Apple</h2>
      <p>Une option, coupée au départ, recopie tes choses à faire dans une liste «&nbsp;{SITE_NAME}&nbsp;» de l&apos;app Rappels. {SITE_NAME} ne lit et ne touche aucune autre liste. Si l&apos;app Rappels est synchronisée avec iCloud, Apple reçoit aussi cette liste. Ce qui est déjà recopié reste dans Rappels quand tu te déconnectes de {SITE_NAME} : efface la liste là-bas si tu n&apos;en veux plus.</p>

      <h2>Images dans les e&#x2060;-&#x2060;mails</h2>
      <p>Une image distante est chargée chez l&apos;expéditeur, qui peut alors savoir que tu as ouvert son message. {SITE_NAME} bloque donc ces images au départ. Tu peux les afficher pour un e&#x2060;-&#x2060;mail, les autoriser pour un expéditeur, ou tout autoriser dans les réglages. Les images cachées, d&apos;un seul point, ne se chargent jamais.</p>

      <h2>Logos des entreprises</h2>
      <p>Pour montrer le logo d&apos;une entreprise, {SITE_NAME} lit une fois l&apos;icône que donne son site, puis la garde sur ton Mac. Ce site voit donc une visite venant de ton adresse internet, sans cookie et sans savoir quel e&#x2060;-&#x2060;mail tu as reçu. Aucun service ne se place entre les deux. Un réglage coupe les logos.</p>

      <h2>La démo dans le navigateur</h2>
      <p>La démo de ce site montre une boîte inventée. Elle ne te demande aucun compte et ne lit aucun de tes e&#x2060;-&#x2060;mails. Un cookie retient pendant un jour que la démo est ouverte, et ton navigateur garde une copie des messages inventés. Ils sont effacés quand tu cliques sur «&nbsp;Quitter&nbsp;». Ce que tu écris dans la démo passe par le serveur du site, qui le garde en mémoire le temps de la démo sans l&apos;envoyer à personne : n&apos;y mets rien de confidentiel.</p>

      <h2>Règles de Google</h2>
      <p>L&apos;utilisation et le transfert des informations reçues des API Google respectent les <a href="https://developers.google.com/terms/api-services-user-data-policy">règles sur les données utilisateur des services d&apos;API Google</a>, y compris leurs exigences d&apos;utilisation limitée. Ces données ne servent ni à la publicité, ni à entraîner des modèles d&apos;intelligence artificielle, et personne ne les lit.</p>

      <h2>Retirer l&apos;accès</h2>
      <p>Déconnecte-toi depuis les réglages : l&apos;app demande à Google d&apos;annuler l&apos;autorisation, si ton Mac est en ligne. Tu peux le vérifier dans la page <a href="https://myaccount.google.com/connections">Applications connectées</a> de ton compte Google. Tes messages ne bougent pas : ils sont chez Gmail.</p>

      <h2>Version modifiée par quelqu&apos;un d&apos;autre</h2>
      <p>{SITE_NAME} est un logiciel libre : chacun peut le modifier. Cette page décrit <a href={REPO_URL}>le code d&apos;origine</a>. Si tu utilises une version modifiée, adresse-toi à qui la distribue.</p>

      <h2>Une question</h2>
      <p><a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
