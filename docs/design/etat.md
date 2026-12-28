# État du design : Pli pour iPhone

Phase : MVP, utilisable au quotidien, pas publié
Plateforme : iOS 26 et plus, SwiftUI, dossier `ios/`, moteur `PliKit` partagé avec le Mac
Dernière revue : 28/12/2026, quatre relectures de code corrigées, parcours principaux joués dans le simulateur avec la boîte de démonstration. Pas de revue exhaustive de tous les écrans.

## Corrections ouvertes

- Pastille des non-lus un peu ovale en très grand texte.
- « Re: » encore affiché dans l'objet des brouillons.
- Une discussion dont un envoi a échoué n'est pas marquée dans la liste.
- Extrait d'un brouillon vide : la signature s'affiche à la place.
- Un destinataire tapé sans adresse complète n'est pas gardé dans le brouillon.
- Feuille « Quand » en très grand texte : l'heure des raccourcis passe sur deux lignes.

## Pas vérifié

- La notification d'une relance à l'heure dite, une relance partagée entre un vrai iPhone et un vrai Mac, et « Envoyer et suivre » dans un vrai Gmail : joués sur la démo seulement.
- Réveil en arrière-plan décidé par l'iPhone, et envoi repris à ce moment-là : impossible dans le simulateur.
- Photo encore dans iCloud, retour haptique, défilement réel : sur le téléphone seulement.
- Annulation de la page de connexion Google.
- Dossiers déplacés à la voix (« Monter », « Descendre » de VoiceOver), et un libellé refusé par Gmail en le déplaçant.

- « Repartir à neuf » jusqu'au bout sur l'iPhone : la démo n'a pas de courrier assez vieux. Le compte et le cas vide sont vérifiés, le geste lui-même est couvert par les essais de `PliKit`.
- Règles, signature, réponse d'absence et libellés enregistrés dans un vrai Gmail depuis l'iPhone : essayés sur la démo seulement.
- Une tâche sans e-mail partagée entre un vrai Mac et un vrai iPhone : attend la version Mac qui les connaît. Les tâches nées d'un e-mail passent déjà dans les deux sens.
- La notification d'une tâche sans e-mail, à l'heure dite.
- Une tâche qui se répète, partagée entre un vrai iPhone et un vrai Mac : essayée avec un faux Rappels seulement. Le Mac doit d'abord reprendre ces commits.
- La discussion d'un service et la liste jour par jour avec le vrai courrier : vues sur la démo seulement.
- Une vraie invitation reçue de Google Agenda ou d'Outlook : les essais lisent des exemples de leur format.

## Décisions prises

- 28/12/2026 : les tâches passent par la liste « Pli » de Rappels (accord de Lilian). Les rendez-vous vont dans Calendrier, jamais les tâches : Calendrier montre déjà les rappels datés.

- 28/12/2026 : l'iPhone reprend les fonctions du Mac (graphiques d'Accueil, filtres et vues, sélection multiple, ménage, fiche d'une personne, libellés, règles, signature, absence, 2 minutes). Restent propres au Mac : raccourcis clavier, mode Zen, répondre depuis l'Accueil.
- 28/12/2026 : repris de Gmail à la demande de Lilian : lignes aérées, libellé et trombone sur la ligne, dossiers avec icônes et compteurs, réglages en rubriques colorées. Pas repris : la barre de recherche en haut, la recherche reste sous le pouce.

- 28/12/2026 : une tâche s'écrit aussi sans e-mail, et un rappel écrit à la main dans la liste « Pli » de Rappels arrive dans Pli. Essayé dans les deux sens avec l'app Rappels du simulateur.
- 28/12/2026 : bulles à la taille de WhatsApp (demande de Lilian) : texte plus grand, 84 % de la largeur, heure en coin au bout de la dernière ligne. L'étiquette du sujet s'efface avant de passer sous l'en-tête.
- 28/12/2026 : sur iPhone, les boutons flottants sont des icônes seules (demande de Lilian). Le jaune va à « écrire » (`FloatingButton`, `isMain`), le tri passe en verre à côté. Les actions du tri et de l'envoi gardent leurs mots.

- 28/12/2026 : l'app s'ouvre sur Inbox, qui réunit tous les e-mails, avec Notifications, Publicités et Newsletters à côté (demande de Lilian : le tri sur « Personnes » peut se tromper). Réglable dans les réglages d'Inbox. Les notifications et la pastille de l'icône restent réservées aux personnes.
- 28/12/2026 : « À relancer » ne montre que les messages suivis exprès. La cloche, à côté du trombone, change « Envoyer » en « Envoyer et suivre » : sans réponse au jour dit, le message revient ; une réponse efface la relance toute seule.
- 28/12/2026 : Todoist est la référence des tâches (demande de Lilian) : date reconnue et surlignée en écrivant, feuille « Quand » avec raccourcis, calendrier et heure.
- 28/12/2026 : À faire se lit jour par jour, d'après Todoist et des écrans vus sur Mobbin (accord de Lilian) : En retard, Aujourd'hui, chaque jour qui vient, Plus tard. « Replanifier » déplace tous les retards d'un geste, avec un seul « Annuler ». Quand tout est coché, l'écran le dit avec le nombre de tâches faites dans la journée.
- 28/12/2026 : une tâche peut se répéter. Ça s'écrit (« tous les lundis à 19h ») ou se choisit dans « Quand ». Cochée, elle repart à la prochaine date et laisse une copie faite.
- 28/12/2026 : discussion d'un service automatique jugée « pas très belle » par Lilian : titre dit une seule fois, e-mail mis en page aligné au bord, moins d'habillage autour.
- 28/12/2026 : les deux minutes sont en bas du tri et s'ouvrent sur un écran au cercle, avec le message à traiter.
- 28/12/2026 : le tri ne repropose plus un e-mail resté dans Inbox et déjà noté dans À faire, sauf nouveau message depuis.

- 28/12/2026 : pas de lien avec Todoist, tout le monde ne l'utilise pas (Lilian). Les tâches vivent dans À faire ; Todoist reste une référence de design.
- 28/12/2026 : sur Mac aussi, Inbox réunit tout ; Notifications, Publicités et Newsletters restent dans la barre latérale (Lilian). À brancher par le fil Mac (`gatherInbox`).
- 28/12/2026 : la cloche disparaît quand personne d'autre que moi ne reçoit le message. Le message en partance montre la cloche et le jour. Une relance arrivée compte dans « À relancer », pas aussi dans « À faire ».

## Décisions en attente

Aucune.

Prochaine étape : avis de Lilian sur la liste jour par jour et les répétitions après usage sur son iPhone, puis essai d'une tâche répétée entre les deux vrais appareils après la prochaine version Mac.

## Reprise technique

- `ios/scripts/build.sh` compile pour le simulateur, `build.sh device` pour un iPhone.
- Options Debug : `-demo YES`, `-lectureSeule YES`, `-onglet`, `-dossier`, `-ouvre`, `-tri YES`, `-reglages YES`, `-dossiers YES`, `-releve 6`, `-rappels YES`, `-coupe YES`, `-base nom`, `-invitation YES` (les fichiers de la démo deviennent une invitation), `-panneau filtres|menage|neuf|infos`, `-vraisRappels YES` (la démo dans l'app Rappels du simulateur), `-refuse YES`, `-suivi YES` (la démo a déjà un message suivi, sans réponse), `-graine chemin.json` (échanges d'essai chargés en plus), `-taches YES` (liste remplie) ou `-taches fini` (tout coché) : ces deux dernières ouvrent À faire d'elles-mêmes, sans `-onglet`.
- Un sélecteur système (photos, fichiers) retire le clavier : la vue qui le présente ne doit pas dépendre du focus.
- Une question posée par `app.ask` s'affiche dans la feuille du dessus : toute nouvelle feuille porte `Asks`.
- Un menu d'appui long se met dans une vue à part, pas dans une méthode `@ViewBuilder`.
- Un geste UIKit posé sur une liste de boutons (`UIGestureRecognizerRepresentable`) n'est reconnu que si son délégué accepte les autres gestes ; il refuse les défilements, sinon le panneau bouge avec la ligne.
- Un repère de coordonnées nommé ne traverse pas `NavigationStack` : mesurer dans `.global`.
- L'aperçu de lien de `WKWebView` ouvre la page chez l'expéditeur : toujours fournir sa propre configuration de menu. L'enregistrement d'une image demande `NSPhotoLibraryAddUsageDescription`.
- Un e-mail mis en page attend le lancement de son moteur : `MailPages.warm()` en garde deux prêts.
- Partage des tâches : l'adresse `pli://tache/…` écrite sous chaque rappel porte tout ce qu'il faut à l'autre appareil (`TodoTrail`). Une tâche supprimée dans Pli y laisse un mot, effacé par l'autre appareil ; supprimée dans Rappels, elle reste dans Pli.
- La répétition voyage dans la même adresse (`?r=w1-5-900`). Une ancienne version de Pli l'ignore et la laisse en place. Une occurrence avancée puis cochée revient à sa date normale, comme dans Todoist.
- Le presse-papiers du simulateur est partagé avec celui du Mac : ne pas y écrire pendant un essai.
- Une sélection garde les discussions telles qu'on les a vues (`AppModel.picked`) : un sujet arrivé depuis ne part pas avec elles.
- Une feuille cache l'avis du bas de l'écran : toute nouvelle feuille porte `NoticeBar`.
- Le choix « suivre » d'un brouillon n'existe pas chez Gmail : il est gardé sur l'appareil (`Preferences.followed`), pas partagé.
- Un bouton teinté en verre se reflète sur le bord de ses voisins : le bouton fort d'une rangée est en couleur pleine.
- `EKEventEditViewController` ajoute un rendez-vous sans demander l'accès au calendrier.
