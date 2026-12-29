# État du design : Pli pour iPhone

Phase : MVP, utilisable au quotidien, pas publié
Plateforme : iOS 26 et plus, SwiftUI, dossier `ios/`, moteur `PliKit` partagé avec le Mac
Dernière revue : 29/12/2026, chasse aux bugs et ménage du code (voir plus bas). Avant, le même jour : tour de tous les écrans au simulateur, une capture après chaque clic (voir « Tour des écrans »), et audit du code et des écrans avec `swiftui-pro`, `swiftui-expert-skill`, `ios-hig-design` et Mobbin, corrections vérifiées dans le simulateur avec la boîte de démonstration. Tous les écrans n'ont pas été vus dans toutes les variantes : le détail est plus bas.

## Audit du 29/12/2026

Mesuré dans le simulateur, version optimisée, boîte de 616 échanges et discussion de 400 messages. Le chiffre est le plus long gel de l'écran, pas la durée totale. Les mesures varient avec la charge du Mac : une passe pendant une autre compilation a donné 369 ms à l'ouverture, et le premier lancement après une installation 646 ms.

| | Avant | Après |
|---|---|---|
| Ouvrir une discussion (150 messages) | 690 à 1 099 ms | 139 à 202 ms |
| Charger les échanges plus anciens | 385 à 594 ms | 80 à 246 ms, selon la façon de lancer l'essai |
| Ouvrir le clavier à 400 messages | environ 1,1 s | 547 ms la première fois, 48 ms ensuite |
| Taper une lettre à 400 messages | 27 à 29 ms | 20 à 25 ms |

- Rien de commencé ne se perd : tâche, règle, recherche et message suivi, même si Pli est arrêté ou qu'une notification emmène ailleurs.
- Très grand texte : vu à la plus grande taille sur Inbox, Accueil, À faire, Contacts, Brouillons, discussion, réponse, tri et sa fin, réglages (première page), filtres, ménage, « Quand », fiche de tâche, nouveau message, « Lire en grand », newsletter et bienvenue.
- VoiceOver : textes et gestes relus un à un par un relevé, pas à l'oreille. Allumé dans le simulateur, il ne fige pas davantage les longues discussions (319 ms à l'ouverture sur une passe, 29 ms au pire en défilant).
- Sombre, contraste augmenté et « Différencier sans couleur » : vus sur Inbox, une discussion, À faire et la courbe de l'Accueil.
- Laissé tel quel : première visite d'un onglet (90 à 260 ms), couleurs et bouton jaune choisis par Lilian, boutons flottants, iPhone seul et en portrait.

## Tour des écrans, 29/12/2026

Demande de Lilian : « regarde tous les écrans en cliquant partout, améliore tout ». Fait sur la boîte de démonstration : iPhone 17 Pro en clair partout, en sombre et en très grand texte sur une partie des écrans, dix écrans sur iPhone SE. Corrigé et revu à l'écran :

- La fiche d'une personne disparaissait en entier quand on touchait « Ranger dans » ou un membre d'un groupe.
- Le contenu qui défile se lisait à travers l'heure et le titre : il s'éteint avant (`fadesUnderTop`).
- Croix à gauche pour annuler, coche à droite pour enregistrer, dans toutes les feuilles qui se remplissent (`CancelItem`, `SaveItem`). La coche est pâle tant qu'il n'y a rien à enregistrer.
- Un message pas parti se voit dans la liste : « Non envoyé », ou « À vérifier » quand l'envoi a été coupé en route et qu'il est peut-être arrivé (`Pending.isDoubtful`).
- Recherche : les dernières recherches sont proposées, et oubliées à la déconnexion. Dans un résultat, pas d'étiquette : elle coupait le mot trouvé.
- « Mettre à la corbeille » en rouge dans tous les menus. Un seul « … » par discussion, newsletters comprises.
- « 1er janvier » partout. Les adresses proposées en écrivant ne se ressemblent plus par leur seul « .com ».
- Apparence, « Quand » et la fiche d'une tâche refaites dans le même style que les autres feuilles.

## Choisir plusieurs lignes, 29/12/2026

Demande de Lilian : pouvoir sélectionner plusieurs brouillons sur l'iPhone, et, comme dans Gmail, passer des 25 lignes affichées aux 200 de la liste.

- Brouillons : appui long ou avatar, puis cocher. « Supprimer » demande confirmation à partir de deux, avec 8 secondes pour annuler.
- Quand tout ce qu'on voit est coché et que la liste continue, une pastille de verre propose le reste (`ReachBar`). Tous les brouillons se prennent d'un coup. Les discussions se lisent page par page : le compte monte, « Arrêter » garde ce qui est déjà coché. Vu sur Brouillons, Inbox et un filtre.
- La suite ne vient pas (réseau coupé) : c'est dit, avec « Réessayer ». Une ligne décochée le reste.
- Archiver ou jeter demande confirmation à partir de 50 discussions.
- « Annuler » remet les lignes aussitôt, même si la liste s'est relue entre-temps.
- Pas essayé sur la vraie boîte. Pour des discussions que l'iPhone n'a jamais lues, Gmail limite la lecture à environ 130 par minute (calcul d'après son quota, pas une mesure).
- Essai : `-brouillons 200` remplit la démo de brouillons.

## Chasse aux bugs et ménage, 29/12/2026

Demande de Lilian : « Chasse tous les bugs », « Fais du clean code », sur Mac et iPhone. Ici, tout `ios/` ; le moteur et l'app Mac ont été relus à part. Aucun changement de goût, aucune nouvelle fonction.

Corrigé :

- Répondre : le message part à la personne affichée, une adresse tapée en entier est gardée, un envoi sans réseau se dit. Dans un groupe, quand le dernier message n'était que pour moi, une ligne dit que la réponse n'ira qu'à cette personne.
- Rien ne se perd sans prévenir : réglage pas enregistré, tâche commencée, déconnexion avec des messages en attente.
- Notifications relues au réveil de l'app, et un message arrivé juste avant de la quitter s'annonce.
- Listes : une recherche longue le dit, « Réessayer » garde la sélection, « Hors connexion » s'affiche en entier, la ligne d'un brouillon qui s'ouvre ne grandit plus.
- E-mails : liens trompeurs mieux repérés, images distantes bloquées dans Indésirables même quand le blocage est coupé, images dont le nom est écrit avec « %40 » affichées, photo touchée ouverte sans attendre les autres.
- Un e-mail mis en page qui commence par un grand vide débordait, invisible, sur la bulle du dessus : « Voir plus » n'y répondait pas, et un appui long ouvrait le menu du mauvais message. Vu, corrigé et rejoué au simulateur.
- « Réduire les animations » suivi partout. L'écran se remet en veille après les 2 minutes. Une série d'agenda garde son heure.

Ménage : code mort retiré, gestes répétés écrits une seule fois, fichiers trop longs découpés. Le modèle de l'app est réparti dans `App/` (`Questions`, `Links`, `GoogleDoor`, `System`, et `Staging` pour les options d'essai), une page de réglages par fichier dans `Settings/` avec un socle commun (`SettingsForm`), la bulle et la page d'e-mail dans `Chat/` (`BubbleLayout`, `PendingBubble`, `WebPage`).

Revu au simulateur sur la démo après le ménage : six écrans principaux comparés avant et après, réglages, bulles, newsletter en clair et en sombre, brouillons cochés, raccourcis de l'icône, réseau coupé, réseau lent, animations réduites. Essais du moteur : 664, tous bons.

Relu dans le code mais pas joué : « Réessayer » après une coupure pendant « Tout sélectionner », une discussion ouverte sans aucun résumé, une tâche annoncée déjà reportée sur un autre appareil, une série d'agenda d'un autre fuseau, l'enregistrement lent d'une règle.

## Listes flottantes, logos officiels et ronds partout, 29/12/2026

Demandes de Lilian : « l'esprit un peu flottant » dans Inbox, le même avatar que Gmail, et « rond partout, pas carré arrondi ».

- Les lignes tiennent dans une carte claire posée sur le fond de la page (`Look/Floating.swift`), comme sur Mac depuis la version 195 : Inbox, dossiers, brouillons, Dashboard, À faire, Contacts. La carte s'arrête avec la dernière ligne. Le fond blanc a disparu de l'ouverture, de la bienvenue et de derrière le clavier.
- Un bouton discret est blanc sur le fond d'une page (`.quiet`), grisé sur une feuille blanche (`.soft`).
- Tout ce qui sert d'icône est rond : avatars, logos, fichiers joints, invitations, rubriques des réglages, légendes du Dashboard et cachet dans l'app. L'icône de l'écran d'accueil garde la forme d'iOS, qui l'impose.
- Le rond ne coupe pas un logo posé sur son propre fond : `Portrait` le réduit pour qu'il tienne dans le cercle. Une image pleine jusqu'aux bords est coupée comme dans Gmail.
- Logos : Pli lit d'abord le logo officiel que la marque annonce (BIMI, une ligne dans l'annuaire de son nom de domaine), celui que Gmail montre. Comparé à Gmail pour trois grandes marques : identique. Sinon, l'icône du site, comme avant. Les logos déjà gardés sont redemandés une fois.
- Ce que Pli ne peut pas montrer : la photo qu'un expéditeur a mise sur son compte Google. Google ne la donne aux autres apps que pour les personnes des contacts, avec deux autorisations de plus et une reconnexion. À Lilian de choisir.
- Vu au simulateur en clair, en sombre et en très grand texte : Inbox, choix multiple, balayage, brouillons, corbeille, spam, recherche, filtres, ménage, Dashboard, À faire, Contacts, réglages, barre latérale, chargement, ouverture filmée. Le thème Sapin n'a été vu que sur Inbox.
- Le simulateur garde l'ancienne couleur de lancement jusqu'à son redémarrage. Un iPhone peut faire pareil.

## Icône « Le cachet », 29/12/2026

Choisie par Lilian (« La 12 », puis « Dans l'iPhone aussi ») : rabat anthracite et cachet jaune, la même que sur Mac (version 196), en clair comme en sombre.

- `Resources/AppIcon.icon` reprend les quatre calques du Mac, sans verre ni ombre ajoutée. Seule différence : `"squares": "shared"`.
- Vue sur l'écran d'accueil du simulateur en clair et en sombre, et rendue avec `ictool` dans les six styles d'iOS, teinté et transparent compris.
- Dans l'app, le cachet (`Look/Seal.swift`) est le logo : lancement, bienvenue, barre latérale, « Pli n'a pas pu s'ouvrir ». L'enveloppe jaune (`Look/Envelope.swift`) reste dans les petites scènes : rien à faire, fin du tri.
- Écran de lancement : l'image `CachetLancement` est à la racine de `Resources`, pas dans le catalogue. Depuis le catalogue, le lancement s'ouvrait sur un écran vide (filmé au simulateur). Elle est au même endroit que `Seal()` au démarrage : rien ne bouge quand l'app prend le relais.
- Si l'icône change : refaire `Cachet` (112 points) et `CachetLancement` (84 points), en 2x et 3x, avec `ictool --export-image --platform iOS --rendition Default`. Convertir en sRGB, rogner 3 % de chaque bord, puis découper en rond.

## Police d'Apple, 29/12/2026

Choisie par Lilian sur images, après le Mac (version 192). Wix Madefor est retirée de l'app.

- Tout passe par `.pli(taille, graisse)` : `Font.system(style, weight:).scaled(by:)`, qui suit la taille de texte réglée sur l'iPhone. `Font.system(size:)` ne la suit pas : réservé à ce qui a une taille fixe (initiales, chrono, vignettes).
- Mêmes graisses que sur Mac, pas au-dessus de 750. Les nombres du Dashboard sont en 22 points, graisse moyenne.
- Vu au simulateur : Inbox (clair et sombre), discussion, Dashboard, À faire, ajout d'une tâche, tri et son chrono, fiche d'une personne, réglages, « Repartir à neuf », et quatre de ces écrans en très grand texte.

## Agir depuis une notification, 29/12/2026

Repris de la version Mac 191, avec les mêmes mots.

- Appui long sur l'annonce d'un e-mail : « Répondre », « Archiver », « Marquer comme lu ». Le geste ne porte que sur l'e-mail annoncé : un message arrivé depuis reste non lu et garde sa discussion dans Inbox.
- Appui long sur l'annonce d'une tâche : « C'est fait » ou « Demain » (9 h, et l'annonce suit). Une tâche qui a gardé l'objet de son e-mail pour titre ne le redit pas dessous.
- Lu, archivé ou coché ailleurs : l'annonce s'en va au réveil suivant de Pli.
- Un geste qui n'a pas pu se faire se dit : « Pas encore archivé : Pli n'a pas pu le retrouver ».
- « Répondre » avec Pli fermé : le clavier s'ouvre une fois la discussion chargée. Il se perdait avant.
- Liste : « Pas parti : » et « Peut-être pas parti : » en rouge, au lieu de « Non envoyé » et « À vérifier ».
- Code : `App/Told.swift` (boutons et contenu d'une annonce), `App/Alerts.swift` (`act` : le chemin commun des gestes hors de l'écran).
- Essayé sur la démo, Pli fermé : les cinq boutons, le toucher simple, le geste impossible, le retrait. Pas essayé : une vraie annonce sur l'iPhone de Lilian, et le partage avec Rappels juste après « C'est fait ».
- Essais : `-annonce 14 -rappels YES` (deux tâches annoncées à six secondes d'écart, ouvrir sur Inbox), `-lache YES` (réseau coupé en plein envoi), `-releve 6` (le réveil de l'iPhone).

## Échelle, 29/12/2026

Demande de Lilian : « une interface un peu plus léchée, moins grosse », puis « gros titre en haut, c'est pas top », et sur la barre du bas « les icônes sont grosses, le fond derrière chaque icône aussi, le texte n'est pas nécessaire ». Références : Linear, Notion Mail et Todoist.

- Navigation, bas et haut des écrans : voir « Navigation » plus bas, refaite le même jour d'après Proton Mail.
- Texte : 15 pour le principal, 14 pour la suite, 13 et 12 pour les détails, 17 pour un titre de section. Bulles en 16.
- Inbox : avatar 42 (52 avant), 78 points par ligne (92 avant), soit 8 discussions à l'écran au lieu de 6. Contacts : avatar 40, filtres passés en deux icônes en haut.
- Boutons 44 de haut (50 avant), pastilles 32 à 34 avec une zone à toucher de 44, lignes de réglages 44 (58 avant).
- Recherche : le même champ que Contacts, en haut, clavier ouvert en arrivant. « Annuler » le referme.

## Navigation, 29/12/2026

Demande de Lilian, capture de Proton Mail à l'appui : Inbox en premier à gauche, le Dashboard dans son onglet, les catégories en haut « avec de belles icônes », « le même dock » en bas, une barre latérale, et le verre des derniers iOS. Proton Mail n'est pas sur Mobbin et sa barre latérale n'apparaît pas dans ses captures publiques : la nôtre suit celle de ChatGPT (la page s'écarte, coins arrondis).

- Dock (`App/Dock.swift`) : une capsule de verre avec Inbox, Dashboard et À faire, l'onglet choisi montre son nom et son nombre ; puis deux ronds, chercher et écrire (jaune ; « + » dans À faire). « Faire le tri » reste un rond au-dessus. Il remplace la barre du système, que Lilian avait préférée le matin même à une barre fine sans texte : c'est le dessin de Proton qui a changé son avis.
- Le choix du dock glisse d'un onglet à l'autre. Chaque onglet a son propre dock, posé au même endroit, qui part de l'onglet quitté (`AppModel.left`). Tout découle de trois nombres animés (`DockTabs`, `Animatable`) : animés chacun de leur côté, fond, noms et icônes se croisaient.
- Retoucher l'onglet où l'on est remonte en haut. Depuis un dossier, toucher Inbox y ramène.
- Haut d'Inbox : catégories en pastilles de verre avec icône (`ShelfPill`), fixes, la liste passe dessous ; un point jaune dit qu'un message y attend. À droite, « Filtrer » seulement.
- Barre latérale (`App/Drawer.swift`, `App/SideBar.swift`) : bouton à deux traits, ou le doigt depuis le bord gauche. Elle remplace la feuille Dossiers et porte tout : les écrans, Contacts, les dossiers, « Faire le ménage », « Repartir à neuf », les vues, les libellés et les réglages. Dossiers, vues et libellés s'y déplacent par appui long, comme dans Réglages > Libellés (`Look/Movable.swift`).
- Filtrer (`Inbox/FilterSheet.swift`), refait le 29/12/2026 (« un peu effet verre et trouve une autre UI ») d'après les feuilles de Notion, Linear et Copilot : feuille en verre à la hauteur de son contenu, cinq ronds (Non lus, Favoris, Pièce jointe, À répondre, En attente), puis une carte de cinq lignes. Les libellés ont leur page, rangés comme dans la barre latérale. En très grand texte, les ronds deviennent des lignes. Le dock s'efface dessous : ses couleurs faisaient des taches dans le verre.
- « Faire le ménage » (`Inbox/ClutterSheet.swift`) et « Repartir à neuf » (`Inbox/FreshSheet.swift`), passés dans le même style le 29/12/2026 (accord de Lilian). Ménage : quatre ronds (Newsletters, Publicités, Réseaux, Notifications) avec leur nombre, pâles quand une sorte n'est prise qu'en partie ; une carte avec quelques visages et le nombre d'expéditeurs, qui ouvre la liste à cocher et les désabonnements ; « Chercher plus loin » dit aussi où en est la recherche. Repartir à neuf : trois durées en verre, le nombre de sujets au milieu, une carte de ce qui reste, toujours les mêmes lignes pour que rien ne bouge d'une durée à l'autre.
- Titres d'onglet en 20, posés à la main à côté du bouton (`TopTitle`) : `.inlineLarge` envoie le bouton de gauche à droite et recentre le titre en défilant.

## Corrections ouvertes

- « e-mail » peut se couper à son trait d'union en très grand texte.
- « Faire le tri », rond posé au-dessus du dock, couvre l'heure d'une ligne tant qu'on ne défile pas.
- Extrait d'un brouillon vide : la signature s'affiche à la place.
- Un destinataire tapé sans adresse complète n'est pas gardé dans le brouillon.

## Pas vérifié

- La page Signature sur la vraie boîte de Lilian : la panne (« Quelque chose n'a pas marché ») venait d'une réponse de Gmail que Pli ne savait pas lire, très probablement une règle sans critère ou sans action. Cas rejoué dans les essais de `PliKit` et vu au simulateur (`-essaiRegles vide` ou `illisible`) : Signature et Absence s'ouvrent, Règles dit ce qui bloque. Pas sur le vrai compte. Si la page refuse encore, elle écrit maintenant l'endroit exact, sans rien de privé.

- La notification d'une relance à l'heure dite, une relance partagée entre un vrai iPhone et un vrai Mac, et « Envoyer et suivre » dans un vrai Gmail : joués sur la démo seulement.
- Réveil en arrière-plan décidé par l'iPhone, et envoi repris à ce moment-là : impossible dans le simulateur.
- Photo encore dans iCloud, retour haptique, défilement réel : sur le téléphone seulement.
- Annulation de la page de connexion Google.
- Écoute réelle de VoiceOver, et fluidité mesurée sur le téléphone lui-même.
- Un message en échec et l'écran « Pli n'a pas pu s'ouvrir » en très grand texte : corrigés dans le code, pas vus.
- Dock, pastilles et barre latérale au doigt sur le vrai téléphone, avec la vraie boîte : vus dans le simulateur sur la démo.
- Raccourcis de l'icône quand une feuille est ouverte, libellé ou signature commencés : même mécanique que la notification et la règle, qui sont vérifiées.
- iPad et paysage : l'app est réglée pour l'iPhone en portrait.
- Dossiers déplacés à la voix (« Monter », « Descendre » de VoiceOver), et un libellé refusé par Gmail en le déplaçant.

- « Repartir à neuf » jusqu'au bout sur l'iPhone : la démo n'a pas de courrier assez vieux. Le compte et le cas vide sont vérifiés, le geste lui-même est couvert par les essais de `PliKit`.
- Règles, signature, réponse d'absence et libellés enregistrés dans un vrai Gmail depuis l'iPhone : essayés sur la démo seulement.
- Une tâche sans e-mail partagée entre un vrai Mac et un vrai iPhone : attend la version Mac qui les connaît. Les tâches nées d'un e-mail passent déjà dans les deux sens.
- Une tâche qui se répète, partagée entre un vrai iPhone et un vrai Mac : essayée avec un faux Rappels seulement. Le Mac doit d'abord reprendre ces commits.
- La discussion d'un service et la liste jour par jour avec le vrai courrier : vues sur la démo seulement.
- Une vraie invitation reçue de Google Agenda ou d'Outlook : les essais lisent des exemples de leur format.

## Décisions prises

- 28/12/2026 : les tâches passent par la liste « Pli » de Rappels (accord de Lilian). Les rendez-vous vont dans Calendrier, jamais les tâches : Calendrier montre déjà les rappels datés.

- 28/12/2026 : l'iPhone reprend les fonctions du Mac (graphiques d'Accueil, filtres et vues, sélection multiple, ménage, fiche d'une personne, libellés, règles, signature, absence, 2 minutes). Restent propres au Mac : raccourcis clavier, mode Zen, répondre depuis l'Accueil.
- 28/12/2026 : repris de Gmail à la demande de Lilian : lignes aérées, libellé et trombone sur la ligne, dossiers avec icônes et compteurs, réglages en rubriques colorées. Pas repris : la barre de recherche en haut d'Inbox, la recherche a son onglet.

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

- 29/12/2026 : navigation d'après Proton Mail (voir « Navigation »). L'accueil s'appelle Dashboard sur iPhone, Contacts et les réglages passent dans la barre latérale.
- 29/12/2026 : les libellés se déplacent aussi dans Réglages > Libellés (demande de Lilian).

## Décisions en attente

Aucune.

Prochaine étape : avis de Lilian sur le dock, la barre latérale et les trois feuilles en verre après usage sur son iPhone, puis essai d'une tâche répétée entre les deux vrais appareils après la prochaine version Mac.

## Reprise technique

- iOS cache la vue qui porte un `Menu` tant qu'il est ouvert ; si elle touche les deux bords de l'écran, il cache toute la feuille. Une ligne qui ouvre un menu passe par `opensMenu` (`Look/Controls.swift`), avec `inset: 10` quand elle est pleine largeur.
- `Section("…") { Picker }` dans un menu n'affiche pas son titre : mettre des `Toggle` dans la section.
- `Color.clear.frame(height: 0).background(…, ignoresSafeAreaEdges: .top)` ne s'étend pas dans un `overlay` : lire `safeAreaInsets.top` avec un `GeometryReader`.
- Un bouton `.confirmationAction` éteint devient un gros rond gris foncé : `SaveItem` montre une icône pâle à la place.
- Rejouer un envoi coupé : `-latence 3`, envoyer, attendre « Envoi… », tuer l'app, relancer la même `-base`.

- `ios/scripts/build.sh` compile pour le simulateur, `build.sh device` pour un iPhone.
- Options Debug : `-demo YES`, `-lectureSeule YES`, `-onglet`, `-dossier`, `-ouvre`, `-tri YES`, `-reglages YES`, `-dossiers YES`, `-releve 6`, `-rappels YES`, `-coupe YES`, `-base nom`, `-invitation YES` (les fichiers de la démo deviennent une invitation), `-panneau filtres|menage|neuf|infos`, `-mesure p:adresse` avec `-seulement discussion` ou `-seulement liste` (chronomètre l'écran, résultat dans `tmp/mesure.txt`), `-vraisRappels YES` (la démo dans l'app Rappels du simulateur), `-refuse YES`, `-suivi YES` (la démo a déjà un message suivi, sans réponse), `-graine chemin.json` (échanges d'essai chargés en plus), `-taches YES` (liste remplie) ou `-taches fini` (tout coché) : ces deux dernières ouvrent À faire d'elles-mêmes, sans `-onglet` : avec lui, la liste reste vide quatre secondes et les tâches nées d'un e-mail manquent.
- Un sélecteur système (photos, fichiers) retire le clavier : la vue qui le présente ne doit pas dépendre du focus.
- Une question posée par `app.ask` s'affiche dans la feuille du dessus : toute nouvelle feuille porte `Asks`.
- Un menu d'appui long se met dans une vue à part, pas dans une méthode `@ViewBuilder`.
- Un geste UIKit posé sur une liste de boutons (`UIGestureRecognizerRepresentable`) n'est reconnu que si son délégué accepte les autres gestes ; il refuse les défilements, sinon le panneau bouge avec la ligne.
- Un repère de coordonnées nommé ne traverse pas `NavigationStack` : mesurer dans `.global`.
- L'aperçu de lien de `WKWebView` ouvre la page chez l'expéditeur : toujours fournir sa propre configuration de menu. L'enregistrement d'une image demande `NSPhotoLibraryAddUsageDescription`.
- Un e-mail mis en page attend le lancement de son moteur : `MailPages.warm()` en garde deux prêts (`Chat/WebPage.swift`).
- Partage des tâches : l'adresse `pli://tache/…` écrite sous chaque rappel porte tout ce qu'il faut à l'autre appareil (`TodoTrail`). Une tâche supprimée dans Pli y laisse un mot, effacé par l'autre appareil ; supprimée dans Rappels, elle reste dans Pli.
- La répétition voyage dans la même adresse (`?r=w1-5-900`). Une ancienne version de Pli l'ignore et la laisse en place. Une occurrence avancée puis cochée revient à sa date normale, comme dans Todoist.
- Le presse-papiers du simulateur est partagé avec celui du Mac : ne pas y écrire pendant un essai.
- Une sélection garde les discussions telles qu'on les a vues (`AppModel.picked`) : un sujet arrivé depuis ne part pas avec elles.
- Une feuille cache l'avis du bas de l'écran : toute nouvelle feuille porte `NoticeBar`. Celui d'avant l'ouverture attend derrière (`hides`) et revient quand on la referme.
- Le choix « suivre » d'un brouillon n'existe pas chez Gmail : il est gardé sur l'appareil (`Preferences.followed`), pas partagé.
- Un bouton teinté en verre se reflète sur le bord de ses voisins : le bouton fort d'une rangée est en couleur pleine.
- Une ligne « nom + date » utilise `RowHead`, une pastille `.pill(…)`, un écran plein `Roomy` : ils tiennent en très grand texte. Derrière une action glissée : `Theme.swipe`, jamais `Theme.primary`, trop clair en sombre pour un dessin blanc.
- `.clipped()` coupe l'image, pas le toucher. Une vue UIKit plus haute que son cadre refuse elle-même le doigt en dehors (`WebPage.Page.point(inside:)`) ; une vue SwiftUI prend `.contentShape`.
- Mesurer deux versions coup sur coup, lancées de la même façon, avant de conclure : la charge du Mac double les chiffres. VoiceOver s'allume dans le simulateur par le réglage `VoiceOverTouchEnabled` de `com.apple.Accessibility` ; le rapport de `-mesure` dit s'il l'est.
- `-lectureLente 9` : une pièce jointe met neuf secondes à venir. L'état « en lecture » vit dans `AppModel.attaching`, pas dans la barre de réponse.
- `EKEventEditViewController` ajoute un rendez-vous sans demander l'accès au calendrier.
- `accessibilityHidden` ne traverse pas les écrans du système (`TabView`, `NavigationStack`), et le poser sur le seul contrôleur d'onglets ne suffit pas : `Drawer.hush` le pose sur chacun.
- Une vue qui bouge avec son masque, son fond et son voile passe par un seul `ViewModifier` `Animatable` : sinon chacun suit sa propre animation et ils se décalent.
- Une feuille en verre se fait avec `GlassSheet` (`Look/GlassSheet.swift`) et ses pièces : `RoundMarks`, `SheetCard`, `SheetLine`, `SheetValue`, `SheetRule`. Elle prend la hauteur de son contenu, garde son bouton en bas et monte pour une page longue (`showsPage`). Ajouter le panneau à `Panel.isGlass` : le dock et l'avis d'en dessous s'effacent, leurs couleurs feraient des taches.
- Pourquoi `GlassSheet` : le verre ne reste que sans `presentationBackground`, sans fond dans le contenu et à hauteur partielle (à `.large`, le système la rend pleine) ; une page poussée apporte un fond plein (`.containerBackground(.clear, for: .navigation)`) ; changer les hauteurs permises fait sauter la feuille, il faut ajouter la nouvelle puis y aller par `selection` ; une page poussée dans le même instant garde la hauteur d'avant, et sa liste s'arrête au milieu.
