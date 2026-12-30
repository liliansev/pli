import type { Metadata } from "next"
import { Letter } from "@/components/site/letter"
import { CONTACT_LABEL, CONTACT_URL, REPO_URL, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Confidentialité · ${SITE_NAME}`, description: "Ce que l'app Mac de Pli lit dans ta boîte Gmail, par où passent tes messages et ce qui reste sur ton Mac.", alternates: { canonical: "/confidentialite" } }

export default function Privacy() {
  return (
    <Letter title="Confidentialité" date="30 décembre 2026" intro={`${SITE_NAME} 2 pour Mac lit ta boîte Gmail pour te l’afficher. ${SITE_NAME} ne vend pas tes messages et ne les stocke sur aucun de ses serveurs.`}>
      <h2>À quoi {SITE_NAME} accède</h2>
      <p>Quand tu connectes Gmail, Google te demande d&apos;autoriser deux choses :</p>
      <ul>
        <li><strong>lire, écrire, envoyer et supprimer tes e&#x2060;-&#x2060;mails</strong>, pour afficher les discussions, répondre, trier et vider la corbeille ;</li>
        <li><strong>gérer tes réglages Gmail de base</strong>, pour la signature, la réponse d&apos;absence et les filtres.</li>
      </ul>
      <p>{SITE_NAME} lit aussi ton nom et ton adresse. Ouvrir une discussion marque ses messages comme lus. Si tu as programmé un rappel, l’app peut aussi remettre l’e-mail dans Inbox à la date choisie.</p>

      <h2>Où passent tes messages</h2>
      <p>L&apos;app Mac parle directement à Google : tes messages et ton accès ne passent par aucun serveur de {SITE_NAME}. Il n&apos;y a ni publicité, ni mesure d&apos;audience. Aucune intelligence artificielle ne lit tes e&#x2060;-&#x2060;mails, sauf si tu branches la tienne dans les réglages. L’option «&nbsp;Mon IA&nbsp;» est désactivée par défaut. Si tu l’actives, ce que ton IA lit peut être transmis à son fournisseur. Une seconde autorisation lui permet de préparer des réponses, de créer des tâches et d’archiver des messages. Elle ne peut ni envoyer de message, ni en supprimer, ni créer de règle.</p>
      <p>«&nbsp;Copier pour mon IA&nbsp;» place une tâche et l&apos;échange d&apos;où elle vient dans le presse-papiers de ton Mac, sans les adresses de l&apos;en-tête ni les signatures. {SITE_NAME} n&apos;envoie rien : c&apos;est toi qui colles le texte où tu veux, et le service que tu choisis a ses propres règles.</p>

      <h2>Ce qui reste sur ton Mac</h2>
      <ul>
        <li>L&apos;accès donné par Google, rangé dans le Trousseau de macOS.</li>
        <li>Une copie de tes messages, pour s&apos;ouvrir vite et rester lisible sans réseau. {SITE_NAME} télécharge d&apos;avance les trois derniers mois. Tu choisis cette durée dans les réglages. La copie n&apos;entre pas dans les sauvegardes Time Machine.</li>
        <li>Tes réponses en cours, tes phrases de réponse rapide et tes choix par expéditeur, comme la catégorie ou l’affichage des images.</li>
        <li>Tes choses à faire, avec leur date, et tes vues, c&apos;est-à-dire les filtres que tu gardes.</li>
        <li>Dans «&nbsp;Aujourd’hui&nbsp;», l’onglet «&nbsp;Statistiques&nbsp;» affiche les courbes des e-mails reçus et traités, ainsi que le bilan de ta semaine. Les compteurs ne gardent ni noms ni sujets. Tu peux remettre la semaine à zéro ou désactiver «&nbsp;Montrer mes chiffres&nbsp;» dans les réglages.</li>
        <li>Les logos des entreprises qui t&apos;écrivent.</li>
        <li>Tes préférences d&apos;affichage, dont la photo de fond si tu en choisis une.</li>
        <li>Les pièces jointes que tu ouvres, dans le dossier temporaire de l&apos;app.</li>
      </ul>
      <p>Quand tu te déconnectes, l&apos;accès, la copie des messages, les pièces jointes ouvertes, les réponses commencées, tes phrases de réponse rapide, les choix par expéditeur, tes choses à faire, tes vues, tes chiffres et les logos sont effacés. Tes préférences d&apos;affichage restent. Si l&apos;accès expire tout seul, la copie des messages et les pièces jointes ouvertes restent aussi.</p>

      <h2>Rappels et continuité entre appareils</h2>
      <p>Le réglage «&nbsp;Synchroniser avec Rappels&nbsp;» est désactivé par défaut. Si tu l’actives, tes tâches sont copiées dans la liste «&nbsp;{SITE_NAME}&nbsp;» de Rappels. Cocher, renommer ou dater une tâche dans une app la met à jour dans l’autre. {SITE_NAME} ne lit et ne touche aucune autre liste. Si l&apos;app Rappels est synchronisée avec iCloud, Apple reçoit aussi cette liste. Ce qui est déjà recopié reste dans Rappels quand tu te déconnectes de {SITE_NAME} : efface la liste là-bas si tu n&apos;en veux plus.</p>

      <p>Si tu actives la continuité sur le Mac et l’iPhone, Handoff peut transmettre ta position dans le tri, certaines vues et des réglages. Le texte de tes messages, tes brouillons Gmail et tes pièces jointes ne passent pas par Handoff.</p>

      <h2>Images dans les e&#x2060;-&#x2060;mails</h2>
      <p>Une image distante est chargée chez l&apos;expéditeur, qui peut alors savoir que tu as ouvert son message. {SITE_NAME} bloque donc ces images au départ. Tu peux les afficher pour un e&#x2060;-&#x2060;mail, les autoriser pour un expéditeur, ou tout autoriser dans les réglages. Les images cachées, d&apos;un seul point, ne se chargent jamais.</p>

      <h2>Logos des entreprises</h2>
      <p>Pour montrer le logo d&apos;une entreprise, {SITE_NAME} lit une fois l&apos;icône que donne son site, puis la garde sur ton Mac. Ce site voit donc une visite venant de ton adresse internet, sans cookie et sans savoir quel e&#x2060;-&#x2060;mail tu as reçu. Aucun service ne se place entre les deux. Un réglage coupe les logos.</p>

      <h2>Règles de Google</h2>
      <p>L&apos;utilisation et le transfert des informations reçues des API Google respectent les <a href="https://developers.google.com/terms/api-services-user-data-policy">règles sur les données utilisateur des services d&apos;API Google</a>, y compris leurs exigences d&apos;utilisation limitée. Nous ne lisons pas tes messages et ne les utilisons ni pour la publicité ni pour entraîner une intelligence artificielle. Si tu connectes ton IA, vérifie aussi les règles de son fournisseur.</p>

      <h2>Retirer l&apos;accès</h2>
      <p>Déconnecte-toi depuis les réglages : l&apos;app demande à Google d&apos;annuler l&apos;autorisation, si ton Mac est en ligne. Tu peux le vérifier dans la page <a href="https://myaccount.google.com/connections">Applications connectées</a> de ton compte Google. Tes messages ne bougent pas : ils sont chez Gmail.</p>

      <h2>Version modifiée par quelqu&apos;un d&apos;autre</h2>
      <p>{SITE_NAME} est un logiciel libre : chacun peut le modifier. Cette page décrit <a href={REPO_URL}>le code d&apos;origine</a>. Si tu utilises une version modifiée, adresse-toi à qui la distribue.</p>

      <h2>Une question</h2>
      <p><a href={CONTACT_URL}>{CONTACT_LABEL}</a></p>
    </Letter>
  )
}
