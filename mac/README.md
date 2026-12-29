# Pli pour Mac

La boîte Gmail comme une messagerie, en Swift et SwiftUI (AppKit là où il le faut). Une seule dépendance, Sparkle, pour les mises à jour ; `PliKit` n'en a aucune.

## Ouvrir l'app

```sh
scripts/build-app.sh      # assemble build/Pli.app
open build/Pli.app
```

Il faut Xcode 27. Sans identifiant Google, l'app propose seulement la boîte de démonstration.

## Connecter Gmail

L'identifiant Google de l'app reste hors du dépôt. Crée `google-client.json` ici, puis relance l'assemblage :

```json
{ "client_id": "….apps.googleusercontent.com" }
```

- Dans Google Cloud, le client est de type **iOS** avec l'identifiant `app.pli.mac` : pas de secret, la connexion est protégée par PKCE.
- L'app demande `https://mail.google.com/` et `gmail.settings.basic`.
- L'accès est rangé dans le Trousseau. L'app parle directement à Gmail, sans serveur entre les deux.
- Une copie locale des messages permet d'ouvrir la boîte et les discussions tout de suite. Pli télécharge d'avance les trois derniers mois, à un rythme qui laisse la priorité à ce que tu ouvres. La période se choisit dans Réglages > Compte.
- Cette copie est compressée, exclue des sauvegardes Time Machine et effacée à la déconnexion. Un message supprimé dans Gmail en disparaît aussi.
- `open build/Pli.app --args -lectureSeule YES` ouvre une vraie boîte sans pouvoir la modifier.

## Donner Pli à quelqu'un

`scripts/release.sh` prépare une version pour puces Apple et Intel, sans rien mettre en ligne :

- `build/livraison/Pli.dmg` pour la première installation : on ouvre l'image, on glisse Pli dans Applications, on l'ouvre de là ;
- `build/flux/`, à mettre en ligne en entier : l'app y trouve les versions suivantes.

Deux choses restent hors du dépôt : `maj.json`, avec l'adresse du flux (`{ "feed": "https://…/appcast.xml" }`), et la clé privée `~/.config/pli/maj-cle`. **Cette clé est à sauvegarder** : perdue, les apps déjà installées refuseraient toute mise à jour. Sa moitié publique est dans `Info.plist`.

Pli regarde toutes les quatre heures, télécharge en silence et s'installe quand on quitte. Prête avant, la version se pose aussi avec **Mettre à jour**, en bas de la barre latérale (`App/Updates.swift`, avec [Sparkle](https://sparkle-project.org)). Le flux et les archives sont signés : abîmés ou modifiés, ils sont refusés. Sans adresse de flux, comme dans `build/Pli.app`, rien de tout cela ne démarre.

Tant que Pli n'est pas validé par Apple (compte développeur payant), macOS bloque la première ouverture : **Réglages Système > Confidentialité et sécurité > Ouvrir quand même**, une seule fois. L'adresse Gmail doit aussi figurer parmi les utilisateurs test du projet Google.

## macOS 14 au minimum

L'interface repose sur Observation, arrivé avec macOS 14. Remonter plus haut écarterait des Mac sans rien apporter. L'app n'a été essayée que sur macOS 27.

## Organisation

| Dossier | Contenu |
| --- | --- |
| `Sources/PliKit` | Le moteur : Gmail, connexion, copie locale, regroupement, démo. Sans interface. |
| `Sources/Pli` | L'app : fenêtres, menus, thèmes, réglages. |
| `Tests/PliKitTests` | Les essais du moteur. |
| `Resources` | Icône, droits du bac à sable, Info.plist. |

Affichages (Confort, Compact, Zen), thèmes (Postal, Sapin, Figue) et tailles de texte sont définis dans `Sources/Pli/Look/Look.swift`. En sombre, l'app Mac a sa propre palette : un anthracite neutre, et mes messages sur un papier clair. Elle s'écarte là de la « nuit bleue » de `DESIGN.md`, qui reste celle du web.

Tout ce qui se clique répond à la souris : `.pliTouch` (`Sources/Pli/Look/Choices.swift`) pose un voile sous une icône, une flèche ou une ligne sans fond, `.pliWord` sous un mot, et `IconButton` sous une icône ronde. Une icône qui ne se clique pas dit ce qu'elle signifie dans son infobulle. Une flèche qui ne changerait rien ne s'affiche pas.

Ce qui est recouvert se tait. macOS suit la souris sans regarder ce qui est posé par-dessus : sous une carte, une ligne s'allumerait encore et sa bulle d'aide sortirait. On écrit donc `.pointed` et `.tip` à la place de `onHover` et `help`, et `.behind(…)` sur ce qu'une carte, un tiroir ou une question recouvre (`Sources/Pli/Look/Behind.swift`).

Le fond des discussions se choisit dans **Réglages > Apparence** : un motif différent par discussion (« Varié », comme au départ), un seul motif partout, un fond uni ou une photo. Un motif prend la couleur du thème ou l'une des huit autres. `Look/Backdrop.swift` liste les fonds et `Look/Lining.swift` dessine les motifs. La photo est réduite, débarrassée du lieu et de la date, puis copiée dans le dossier de l'app (`Fond.jpg`) : elle ne quitte pas le Mac, et l'originale n'est pas touchée. En Zen, « Varié » reste uni.

## Inbox, Contacts et notifications

**Inbox** montre les personnes qui t'écrivent, avec le compteur des non-lus. **Contacts** (⌘9) est un carnet : on y choisit quelqu'un pour lire tous ses échanges avec toi, reçus, envoyés, archivés ou à plusieurs. Il se range par date, par nom, par adresse ou par nombre d'e-mails échangés, et son champ de recherche cherche aussi le nom dans Gmail. La liste s'affiche par pages de vingt, la suite vient à la demande.

**Non lus**, à gauche de l'ordre, ne garde que les contacts dont un e-mail attend d'être lu. Ce Mac répond tout de suite depuis son index, puis `checkUnread` demande à Gmail, par paquets de quarante adresses, les anciens que ce Mac n'a jamais vus et ceux qu'on a lus ailleurs. La personne ouverte reste dans la liste, même une fois lue. Depuis ce filtre, on arrive sur le non lu, même sous des mois d'échanges déjà lus. Ce qui avait été archivé sans être lu, ici autrefois ou ailleurs, se règle d'un coup avec **Marquer les archivés comme lus**, en tête de cette liste : Pli compte dans Gmail, demande, et l'annulation rend tout.

Un clic droit sur un contact agit sur **tous nos échanges**, même anciens ou à plusieurs : les archiver, les marquer comme lus, leur donner un libellé ou les jeter (`Mailbox+Exchanges.swift`). Pli lit d'abord dans Gmail ce qui manque à ce Mac, puis fait un seul geste, qui s'annule d'un coup. Sans réseau, il range ce que ce Mac connaît et le dit. Jeter demande confirmation, avec le nombre exact de sujets.

Un contact est une personne qui t'a écrit elle-même, ou à qui tu as écrit. Être en copie du même message ne suffit pas, et les adresses automatiques n'y entrent pas. La table `faces` de `Library+Contacts.swift` retient qui apparaît dans quel échange ; `Mailbox+Contacts.swift` la complète en remontant tes envois dans Gmail, en lecture seule. La lecture commence à la première ouverture du carnet, puis se termine peu à peu en arrière-plan, d'un lancement à l'autre ; elle s'arrête sur un partage de connexion. Le nombre d'échanges compte les e-mails que ce Mac connaît, sans les envois automatiques. Depuis le carnet, une réponse part à la personne : un groupe n'en reçoit une que si tu choisis son sujet.

L'avatar est **rond** pour une personne, **carré** pour un service, et fait de deux pastilles pour un groupe. Tout ce qui arrive dans Inbox est rond. Ailleurs, un envoi automatique est carré, sauf s'il vient de quelqu'un que tu connais : une réponse d'absence garde l'avatar rond de la personne. Les adresses d'accueil (`contact@`, `support@`…) restent des services. La règle est dans `Conversations.isService`.

Dans une discussion, chaque sujet commence par une étiquette à sa couleur, et ses messages suivent sans rien autour. L'étiquette reste en haut pendant qu'on lit la suite, jusqu'à ce que le sujet suivant la pousse dehors. `Topics.swift` choisit les couleurs : deux sujets voisins n'ont jamais la même, et un sujet garde la sienne.

La zone d'écriture a trois lignes de place, et ses boutons suivent ce qu'on fait. Tant qu'on lit : **À faire** (T) et **Archiver** (E). Dès qu'on écrit, qu'on joint un fichier ou qu'on répond à un message précis : **Envoyer et archiver** en jaune, et **Envoyer** à côté, en discret. Ces deux gestes ne sont donc plus dans la barre du haut ; le menu « Autres actions » les garde. « À faire » s'efface quand la discussion a déjà sa tâche, affichée juste au-dessus.

**Envoyer et archiver** (Entrée) envoie la réponse, sort la discussion d'Inbox et ouvre la suivante. **Envoyer** (⌘ Entrée) la laisse dans Inbox. Sans « Envoyer avec Entrée » dans les réglages, ce sont ⌘ Entrée et ⇧⌘ Entrée. « Envoyer » reste seul quand il n'y a rien à ranger : discussion déjà archivée, nouveau sujet, carnet de contacts. Une tâche notée reste dans À faire. « Annuler » ou ⌘Z rend la réponse dans son champ et la discussion dans Inbox. Ce qu'un message a rangé est gardé avec lui (`Pending.tidied`) : s'il ne part pas, même après un redémarrage, tout revient dans Inbox et Pli le dit. La fenêtre d'écriture propose le même choix quand le message répond à un e-mail d'Inbox ou le transmet.

**Envoyer et suivre** : dès qu'on écrit, une cloche apparaît à côté du trombone. Un clic l'allume, et le message reviendra dans trois jours si personne n'a répondu. Un clic sur la cloche allumée propose demain, lundi, un autre jour, ou de ne plus suivre. Le bouton jaune devient « Envoyer et suivre » et archive aussi la discussion quand elle est dans Inbox ; ⌘ Entrée la laisse. Rien n'est suivi tant que le message n'est pas parti, et « Annuler » rend la cloche avec le texte. Le code est dans `Chat/FollowButton.swift`.

Elle ne redit pas le sujet de la réponse, déjà écrit au-dessus. Il n'y apparaît que si on écrit et que la réponse part ailleurs que là où on lit : un sujet choisi exprès, ou plus bas que l'écran. Un brouillon en attente est un petit bouton à côté du trombone, « Reprendre le brouillon ». Pour changer de sujet : l'étiquette, ou **Discussion > Écrire dans un nouveau sujet**.

Dans **Réglages > Général**, coche **Réseaux sociaux**, **Publicités** ou **Newsletters** pour les afficher à part. Les catégories décochées restent dans **Notifications**. Désactive « Séparer Inbox et Notifications » pour retrouver une seule liste. La pastille du Dock et les alertes du Mac suivent Inbox quand le tri est activé.

Pli trie les sujets déjà chargés et les suivants, sans modifier Gmail. Il reprend les catégories sociales et promotionnelles de Gmail et repère les newsletters grâce aux en-têtes de diffusion et à l’adresse d’envoi. Un reçu et une publicité d’une même adresse peuvent donc se trouver dans deux listes distinctes. Un clic droit sur une discussion permet de choisir une catégorie pour cet expéditeur ou de revenir au tri automatique.

Clique sur un libellé parent pour ouvrir ses messages et replier ou déplier ses sous-libellés. Le chevron seul garde la discussion ouverte. Pli mémorise les libellés repliés pour chaque compte. La flèche d'un titre (Dossiers, Vues, Libellés) reste visible quand il cache des lignes ; déplié, elle vient avec la souris.

## Logos

Un avatar montre le logo de l'entreprise, sinon des initiales. Rond pour quelqu'un, carré arrondi pour une entreprise.

- C'est l'icône que le site de l'expéditeur donne lui-même, lue une fois, en HTTPS et sans cookie. Aucun service entre les deux n'apprend qui t'écrit. Une adresse grand public (Gmail, Orange…) n'a pas de logo, et quelqu'un qui écrit depuis son entreprise reste une personne.
- Dans le spam et dans un historique cité, pas de logo : il y aiderait surtout un imposteur.
- Tout est redessiné en petit, gardé sur ce Mac pour s'afficher sans attendre, et effacé à la déconnexion.

## Dashboard et relances

Pli s'ouvre sur le **Dashboard**, première ligne de la barre latérale. Il occupe tout l'écran, sans liste à côté, et montre ce qui t'attend : les choses à faire, les questions auxquelles tu n'as pas répondu depuis moins d'un mois, et les messages que tu as choisi de suivre, restés sans réponse le jour dit. Il cite la question elle-même. `Ask.find` (`Rules/Reminder.swift`) la repère dans le texte avec des règles simples, sur ce Mac : aucun service extérieur, et une demande tournée autrement peut lui échapper. L'échange recopié sous une réponse n'est pas lu comme une demande, même sous une signature pleine de logos : il est retiré, et le début des messages précédents sert à reconnaître une copie que rien ne marque (`Reader.own`). « C'est bon » retire une ligne jusqu'au prochain message. Une discussion ouverte de là glisse par-dessus, et la flèche ou Échap la referme. ⇧⌘H y revient à tout moment.

On **répond sans quitter le Dashboard**. La première personne qui attend est ouverte : son message, avec ce qu'elle demande en gras, et le champ pour lui écrire (R). Entrée envoie à tous ceux qui lisaient la question et archive l'e-mail, ⌘ Entrée envoie sans l'archiver, « Annuler » rend le texte, et la personne suivante s'ouvre avec le champ prêt. Un clic sur une autre ligne l'ouvre à la place, y compris dans « À relancer ». Une réponse commencée dans la discussion avec un fichier ou un autre objet se finit là-bas, où tout se voit. Le code est dans `Main/HomeAnswer.swift`.

En haut, deux blocs. À gauche, **À répondre** puis **À relancer**, qui n'a que des messages envoyés avec « Envoyer et suivre » : Pli ne devine jamais une relance. On y répond, on choisit un autre jour (T), ou « C'est fait, ne plus attendre ». À droite, **À faire** : les trois tâches à l'échéance la plus proche, la date en premier, en retard d'abord, complétées par celles sans date (`urgentTodos`).

En bas, deux dessins disent où tu en es. **Tes mails** trace deux courbes, les mails reçus et ceux que tu as traités, sur douze mois ou douze semaines ; passer dessus donne les nombres de la période, et le dernier bout reste en pointillé tant qu'elle n'est pas finie. Est **traité** ce qui a été lu, ou rangé hors d'Inbox : Gmail ne dit pas quand un e-mail a été réglé. Pli demande seulement combien de messages répondent à une recherche par période, garde le nombre sur ce Mac, et ne recompte que ce qui peut encore changer (`Rules/Flow.swift`, `Mailbox+Flow.swift`). **Ta semaine** dessine tes réponses et tes tris jour par jour, donne les nombres du jour sous la souris, et ne compare à la semaine d'avant que quand c'est mieux. Les deux disparaissent si on éteint **Montrer mes chiffres** (Réglages > Général), où l'on peut aussi remettre la semaine à zéro. Rien que des nombres et des dates, compte par compte, sur ce Mac (`Rules/Journal.swift`). Le code est dans `Main/HomeView.swift`, `Main/HomeBoard.swift` et `Main/HomeFlow.swift`.

**Tout tient dans la fenêtre, sans défiler**, à partir d'environ 700 points de haut. Les dessins prennent la hauteur qui reste (`HomeColumn`), et `HomeFit` (`Rules/HomeFit.swift`) raccourcit le reste quand la place manque : d'abord les textes, puis le nombre de personnes, avec « Tout voir » à côté du titre. Un long message ouvert se resserre autour de sa demande, qui reste entière. Plus bas, ou sur une seule colonne, l'écran défile.

## Faire le tri

La ligne jaune en bas de la barre latérale, ou ⇧⌘T, montre les discussions d'Inbox **une par une**, en plein écran, avec un compteur de ce qui reste. E archive, T en fait une tâche, B la remet à plus tard, → passe, ← revient, M laisse non lu, Échap quitte. Répondre fait avancer. À la fin, l'enveloppe se ferme et une phrase dit ce qui a été fait. La ligne jaune dit combien il en reste, et combien de temps ça te prend d'habitude (la moyenne de tes douze derniers tris, à partir de cinq discussions). Barre latérale masquée, elle passe sur l'accueil. Quand Inbox est vide, elle laisse la place à « Tout est trié ». Le petit son se coupe dans Réglages > Général. Le code est dans `Rules/Sorting.swift`, `Mailbox+Sorting.swift`, `Main/SortCall.swift` et `Main/SortView.swift`.

**R** ouvre la zone de réponse, avec trois lignes de place. Tant qu'on écrit, les lettres sont du texte : les gestes du bas s'effacent, et le bouton jaune « Envoyer et archiver » est le seul qui appelle. Échap, ou « Autres actions », les ramène sans perdre ce qui est écrit ; « Répondre » devient alors « Continuer ». `ReplyBar.swift` dit à `SortBar` où est le clavier (`AppModel.writingIn`).

Un seul bouton est mis en avant, le plus probable : « Répondre » si on te demande quelque chose (`Ask.find` cherche une question ou une tournure comme « peux-tu »), « Archiver » sinon. Une publicité pose aussi des questions, mais n'attend pas de réponse : une mise en page avec un gros titre ou un lien de désinscription (`Reader.isDesigned`) ne compte pas, ni ici ni dans « À répondre », sauf si tu as écrit à cette personne dans un des échanges déjà chargés.

**Déjà dans tes tâches**, une discussion n'a plus besoin d'être notée ni rangée à part : le bas de l'écran ne garde que « Répondre » et « Laisser ». La ligne de la tâche fait le reste. **E**, ou un clic dessus, la coche, archive la discussion et passe à la suivante ; s'il y a autre chose à y voir, un second sujet par exemple, elle coche seulement. **T**, ou un clic sur la date, ouvre trois choix : un autre jour, c'est fait, ou supprimer la tâche, l'e-mail étant archivé à chaque fois. Répondre n'archive plus : on reste, et la ligne demande « Tu as répondu, c'est fait ? ». « Laisser » veut dire « pas encore ». Une relance revenue, elle, est faite dès qu'on écrit. ⌘Z défait chaque geste. Le code est dans `Mailbox+Sorting.swift` (`sortingTodo`, `settle`, `staysAfterReply`). Hors du tri, E archive comme partout, et le bouton dit « Archiver et cocher la tâche » quand c'est le cas (`Mailbox.endsTodo`).

Pendant qu'on trie, Pli lit la suite d'Inbox en arrière-plan et enchaîne : les pages de newsletters ne coupent plus le tri. L'écran de fin n'a qu'un bouton ; toutes les 25 discussions, il demande plutôt si on continue. « Tout est trié » ne s'affiche qu'une fois Inbox lue jusqu'au bout et comparée à la liste complète de Gmail, parce qu'archiver entre deux pages peut en décaler la suite. Sinon, l'écran dit pourquoi il n'en est pas sûr.

### Deux minutes

Ce qui prend moins de deux minutes se règle tout de suite. Pendant le tri, **2** ou le bouton « 2 min » lance le compteur : un anneau se vide autour de l'avatar. Réglée à temps, Pli dit « Réglé en 1 min 12 ». Sinon rien ne sonne et rien ne se ferme : « Encore 2 min », « Sans compteur », ou À faire, mis en avant. Un second appui sur 2 arrête le compteur.

Les **mails rapides** portent l'étiquette « Rapide » sur l'accueil : une question courte, sans pièce jointe à lire, sans devis ni document à préparer (`Rules/Quick.swift`, sur ce Mac). Dans le doute, Pli ne dit rien.

## À faire

**T** transforme un e-mail en tâche. Pli écrit le titre à partir de la demande (« Tu peux m'envoyer la facture ? » devient « Envoyer la facture »), et lit la date s'il y en a une. **Entrée** enregistre et archive l'e-mail, **⌘ Entrée** enregistre et le laisse dans Inbox ; pendant le tri, on passe alors à la discussion suivante. Ce qu'il ne sait pas tourner sans se tromper reste dans les mots de l'expéditeur. Tout se passe sur ce Mac, avec des règles simples (`Rules/Todo.swift`). La liste **À faire** et l'accueil gardent les tâches, un clic ramène à l'e-mail, et une réponse envoyée fait demander « c'est fait ? ». Les tâches cochées restent un mois.

**Avec une date, l'e-mail revient.** Ce soir, demain, lundi, ou un jour et une heure choisis dans le mois : la tâche attend sous « Aujourd'hui », ou sous « Plus tard » à partir de demain, puis l'e-mail remonte en tête d'Inbox à l'heure dite. ↑ et ↓ changent la date sans quitter le titre. **B** (ou ⌃⌘R) ouvre la même carte avec demain déjà choisi.

**Déjà notée**, il n'y a plus rien à écrire : T, B ou un clic sur la date ouvrent une carte sans champ ni bouton « Enregistrer » (`Main/TodoChoice.swift`). On remet la tâche à un autre jour, on la coche ou on la supprime, et c'est fait au premier clic. ↑ et ↓ visent une ligne, Entrée la choisit, E coche, ⌫ supprime. L'e-mail quitte Inbox en même temps, sauf si autre chose y attend ; la carte écrit « et archiver » quand c'est le cas. « Modifier la tâche… », dans le menu d'un clic droit, sert à corriger le titre.

**Copier pour mon IA** (l'étincelle au survol d'une tâche, ou son clic droit) met dans le presse-papiers la tâche, son échéance et l'échange d'où elle vient, avec une demande prête à coller dans Claude ou une autre IA. Rien ne part de Pli : c'est la personne qui colle. Les adresses de l'en-tête, les signatures et les copies des messages précédents sont retirées ; un message transmis garde ce qu'il transmet. Les fichiers joints sont nommés, pour être ajoutés à la main. Un message reçu reste cité ligne par ligne dans l'échange : il ne peut ni en sortir, ni parler à la place de la personne, et les façons courantes de cacher du texte dans une page ne passent pas (`Rules/Brief.swift`, `Reader.told`).

**Nouvelle tâche** écrit une tâche sans e-mail. Dans À faire, elle prend la place d'« Écrire » en haut de la barre latérale, et N ou ⌘N l'ouvrent ; ailleurs, elle est dans le menu Fichier. « Appeler le plombier demain à 14h » choisit demain à 14 h tout seul (`Rules/TodoPhrase.swift`), sauf si on a déjà choisi un jour, et ces mots ne restent pas dans le titre. À l'heure dite, Pli l'annonce. Un clic la montre à droite, à la place de l'e-mail ; Entrée ou un double-clic la corrige. Un rappel écrit à la main dans la liste « Pli » de Rappels devient une tâche de ce genre.

Plusieurs discussions sélectionnées donnent une tâche chacune. Une tâche datée sans heure, depuis Rappels ou une ancienne version, ramène son e-mail à 9 h.

Sous la discussion, la tâche tient sur une ligne, dans l'ordre où on la lit : la case et son titre, qui se cochent d'un même clic, puis sa date, qui ouvre la carte des trois choix. Dès l'envoi d'une réponse, elle demande « C'est fait ? », avec « Pas encore » pour la garder. Choisir un autre jour vaut « pas encore ».

Un e-mail revenu puis archivé ou jeté, ici ou sur le téléphone, coche sa tâche. Si l'échange a repris, il cesse seulement de rester en tête. Si le dernier mot est de toi, la tâche devient une **relance** : l'e-mail ne revient que si personne n'a répondu, ce que Pli vérifie chez Gmail au moment de le ramener.

Gmail n'a pas de rappels accessibles aux autres apps. Les dates sont donc gardées sur ce Mac, compte par compte, et c'est Pli qui remet l'e-mail dans Inbox : il faut qu'il soit ouvert. La notification, elle, arrive même s'il est fermé. Les rappels d'avant cette version deviennent des tâches à la première ouverture. Le code est dans `Mailbox+Todos.swift`, `Mailbox+Reminders.swift` et `Main/Todos.swift`.

**Réglages > Général > Synchroniser avec Rappels**, désactivé au départ, les recopie dans une liste « Pli » de l'app Rappels d'Apple. Cocher, renommer ou dater d'un côté suit de l'autre. Avec le même iCloud et le même compte Gmail, Pli sur l'iPhone reprend ces tâches et rend les siennes, suppressions comprises. L'adresse `pli://tache/…` écrite sous chaque rappel porte de quoi retrouver l'e-mail, avec une empreinte du compte, jamais son adresse. Ce qu'on efface dans l'app Rappels reste dans Pli ; effacer toute la liste arrête la copie. Pli ne lit et ne touche aucune autre liste. Cliquée, cette adresse ne sait qu'ouvrir une tâche déjà connue. La comparaison est dans `Mailbox+Mirror.swift`, le lien avec Apple dans `PliKit/Store/AppleReminders.swift`. La démo n'écrit jamais dans les vrais Rappels.

## Brancher son IA

**Réglages > Général > Mon IA**, éteint au départ, laisse une IA du Mac (Claude, Claude Code, Codex…) chercher et lire les e-mails et les tâches de Pli. Un second réglage la laisse préparer des réponses et des brouillons, noter des tâches et archiver. Elle ne peut ni envoyer, ni supprimer, ni créer de règle. Ce qu'elle lit part chez l'entreprise qui la fait.

- **App Claude** : « Installer… » enregistre l'extension « Pli pour Claude » dans Téléchargements et l'ouvre avec Claude.
- **Les autres** : « Copier les consignes » donne la commande à coller, avec un code secret propre à ce Mac.

L'IA lance `Pli.app/Contents/MacOS/Pli --mcp`, sans fenêtre, qui parle MCP sur l'entrée et la sortie standard (norme 2026-07-28 et les précédentes). Il passe chaque demande à l'app ouverte par une prise locale du dossier de Pli : ni port réseau, ni droit de plus. Pli fermé s'ouvre en arrière-plan. Se déconnecter, changer de boîte ou rétablir les réglages éteint tout et change le code : il faut alors rebrancher l'IA.

Le texte des e-mails arrive cité, sans caractères invisibles, avec la consigne de ne pas obéir à ce qu'il contient. Une IA peut quand même se tromper : ce qu'elle prépare se relit avant d'être envoyé.

## Alléger Inbox

**Faire le ménage…**, au pied de Notifications et dans le menu Discussion, réunit ce qui n'attend pas de réponse. On prend ou on laisse une sorte entière d'un clic (Newsletters, Publicités, Réseaux, Notifications), ou un expéditeur dans la liste en dessous. Les notifications, où sont les colis et les billets, ne partent que si on les coche. Un bouton archive ce qui est choisi, et la cloche barrée se désabonne, toujours après une question.

**Repartir à neuf** archive tout ce qui a plus d'une semaine, d'un mois ou de trois mois. Restent dans Inbox les questions sans réponse, les favoris et les choses à faire. Rien n'est supprimé, ⌘Z annule, et « Tout remettre » reste possible quatre semaines. Le code est dans `Rules/FreshStart.swift`, `Mailbox+Cleaning.swift` et `Main/Cleaning.swift`.

## Vues et filtres

Un filtre combine état, réponse attendue, expéditeur, date, libellés et mots. Gardé sous un nom, il devient une vue dans la barre latérale. À la différence d'un libellé, une vue ne colle rien sur les messages : les discussions y entrent et en sortent toutes seules. Gmail n'a pas cette notion, les vues sont donc gardées sur ce Mac, compte par compte.

Gmail cherche message par message. `Sources/PliKit/Store/Hunt.swift` demande donc une liste par critère, puis garde les fils présents dans toutes. Avant d'afficher « À répondre », « En attente de réponse » ou « Plus d'un mois », `Mailbox+Hunt.swift` vérifie qu'aucun autre fil avec la même personne ne dit le contraire. Tant que tout n'est pas lu, l'app affiche « 12+ » et propose « Chercher plus loin ».

La barre latérale montre d'abord ce qui sert tous les jours : Dashboard, Inbox, À faire, Contacts et Notifications. Les autres catégories se déplient sous Notifications, qui compte tous leurs non lus tant qu'elle est repliée. Favoris, Envoyés, Brouillons, Archives, Spam et Corbeille sont dans **Dossiers**, replié au départ. Un groupe replié garde visible la ligne où l'on se trouve. Le code est dans `Rules/SideGroup.swift` et `Main/Sidebar.swift`.

**Tout s'y déplace à la souris**, chaque ligne parmi les siennes : les lignes du haut, les catégories sous Notifications, les dossiers, les vues, les libellés et les groupes, qu'on prend par leur titre. Un trait montre où la ligne va se glisser, Échap laisse tout en place. L'ordre est gardé sur ce Mac, et une nouvelle venue se range derrière sa voisine habituelle (`Rules/Arrangement.swift`). Posé **sur** un autre, un libellé entre dedans : Pli le renomme alors dans Gmail, avec ses sous-libellés, et « Annuler » rend tout. Pour l'en sortir par le bas, on lâche plus à gauche. **Réglages > Libellés** a les mêmes gestes. Les listes de macOS ne disent pas sur quelle ligne on lâche : `Look/Movable.swift` suit donc la souris lui-même et rend les simples clics intacts.

**Réglages > Général > Réglages par défaut** remet l'ordre de la barre latérale, ou tout ce que règlent Général et Apparence. Ni les e-mails, ni les tâches, vues, signature, règles et libellés, ni les accords donnés au Mac ne changent.

Une action groupée ne touche que les sujets que la liste montrait. Sur une petite fenêtre, la barre latérale devient un tiroir.

## Clic droit sur un message

Il propose les mêmes actions que la petite flèche à côté du message, que ce soit une simple bulle ou un e-mail mis en page. Sur une sélection, un lien ou une image, on peut aussi les copier. Le menu du navigateur (« Recharger ») n'apparaît plus : `Page.willOpenMenu`, dans `Chat/MailWeb.swift`.

## Mettre en forme

On écrit en Markdown, dans un nouveau message comme dans une réponse : `**gras**`, `_italique_`, `~~barré~~`, `# titre`, `- liste`, `1. liste`, `> citation`, `[texte](adresse)`, `` `code` ``. Le champ montre le résultat pendant la frappe, et le destinataire reçoit un e-mail mis en forme, sans les signes. Les boutons sous le texte, le clic droit et les raccourcis (⌘B, ⌘I, ⌘K…) posent les signes à ta place.

`Sources/PliKit/Rules/Markdown.swift` est le seul lecteur de ces signes : il sert au champ, à la bulle et au HTML envoyé. La version texte de l'e-mail garde la saisie telle quelle, ce qui permet de rouvrir un brouillon avec ses signes.

**Brouillons se lit comme Inbox** (`Compose/DraftPane.swift`, `Store/Mailbox+Drafts.swift`) : un clic ouvre le brouillon à droite de la liste, Entrée ou un double clic met le clavier dans son texte, Échap le rend à la liste. Passer à un autre enregistre ce qu'on a changé, sans déplacer sa ligne : elle remonte en tête quand on revient dans le dossier, sinon un double clic tomberait sur la voisine. La liste arrive avec le texte de chaque brouillon, qui s'ouvre donc sans attendre ; la relire ne redemande à Gmail que les versions qu'on n'a pas encore. Maj, ⌘ clic et ⌘A en choisissent plusieurs, et ⌫ les supprime ensemble : Gmail n'a pas de corbeille pour les brouillons, donc Pli demande avant et laisse huit secondes pour annuler. Un envoi depuis là reste dans la liste, sans ouvrir le suivant. Le bouton en haut à droite l'ouvre dans sa propre fenêtre.

Ce qu'on tape est recopié sur ce Mac toutes les cinq secondes, en plus de l'enregistrement en quittant : un arrêt brutal n'emporte rien. Un message dont la fenêtre se ferme est d'abord écrit sur ce Mac, puis rangé dans les brouillons Gmail. Sans réseau, après une expiration de l'accès ou un arrêt brutal, il attend dans **Brouillons** et rejoint Gmail dès que possible (`Store/Unsaved.swift`). Annuler un envoi rouvre la fenêtre où il a été écrit, avec ses copies cachées et le message transféré.

## Pièces jointes

Une bulle a une taille maximale : environ une demi-page, un peu plus pour le dernier message. Au-delà, **Voir plus** déplie la suite sur place et **Voir moins** la replie ; l'icône d'à côté, ou Espace, ouvre le message en grand. Espace prend le message sous la souris, ou le dernier de la discussion quand elle est ailleurs. La mesure est dans `Chat/Crop.swift`.

La signature de l'autre personne ne s'affiche pas dans la bulle : **Voir plus** la montre sous un petit trait, et **Voir moins** la cache. Le mot reste sous la souris, c'est le message qui monte. `HTML/Signature.swift` la repère même quand le logiciel ne l'a pas marquée, à la fin du message : le nom de l'expéditeur ou son adresse, avec un téléphone, un e-mail ou un site tout près, puis un métier, une adresse postale, des logos, une mention légale. Une fois les logos et les tableaux mis de côté, beaucoup de messages « mis en page » redeviennent de simples bulles.

Une phrase cachée serait pire qu'une signature de trop. Une ligne que Pli ne reconnaît pas est donc une phrase, et au moindre doute tout reste : des coordonnées annoncées dans le message (« voici mon numéro »), un jour, une heure, un montant, un code ou un IBAN, un « PS » ou une question en dessous, un formulaire rempli, le nom de quelqu'un d'autre, une photo jointe, un envoi en nombre. Mes propres messages restent tels que je les ai écrits. Le nom écrit juste après « Cordialement » finit la lettre : il reste aussi. « Envoyé de mon iPhone » s'en va sans bouton. La recherche trouve toujours un numéro caché, « Voir la mise en page d'origine » montre l'e-mail tel qu'il est arrivé, et un brouillon n'est jamais raccourci.

Les fichiers et les photos d'un message se posent sous sa bulle, dans leur propre carte. **Tout enregistrer** les range d'un coup dans un dossier, sans rien remplacer. Espace, la souris sur un fichier, en montre l'aperçu.

Le bouton de volet, en haut à droite de la discussion, ouvre les **infos** (⌘I). Les pièces jointes sont l'onglet d'à côté, avec leur nombre ; ⇧⌘I ou le trombone d'un sujet y vont directement. On y trouve toutes les pièces jointes échangées, mois par mois, avec une recherche et un tri entre documents et photos. Celles que ce Mac n'a pas encore viennent de Gmail au fil du défilement, en lecture seule. « Aller au message » remonte la discussion jusqu'au bon endroit. Dans Contacts, le volet est ouvert d'office tant qu'on ne l'a pas fermé.

Une image de signature n'est ni une photo ni une pièce jointe. `HTML/Pieces.swift` la reconnaît à sa place (signature déclarée, après « Cordialement », dans un message cité), à sa taille, à son nom, et à ce qu'elle revient d'un sujet à l'autre. Au moindre doute, elle se montre. Rien n'est perdu : le bas du volet garde les images mises de côté, et un clic droit corrige Pli dans les deux sens. Le tri est gardé sur ce Mac (`Library+Pieces.swift`) et la liste vient de `Mailbox+Pieces.swift`.

Une invitation d'agenda (`.ics`) n'est pas une pièce jointe non plus : ni sous la bulle, ni dans le volet et ses nombres, ni sur l'accueil, ni avec le filtre « Pièce jointe ». Elle reste tout en bas du volet, repliée. **Réglages > Général > Ignorer les invitations d'agenda**, activé au départ, les remet avec les autres quand on l'éteint. `has:attachment` tapé dans la recherche garde le sens de Gmail.

## Ce qu'un expéditeur ne peut pas faire

Un e-mail s'affiche sans script, sans formulaire et sans redirection. `HTML/Safety.swift` s'occupe du reste :

- Les images d'un point, qui servent à savoir quand un e-mail est ouvert, ne se chargent pas. Celles qui n'annoncent pas leur taille sont arrêtées par **Réglages > Général > Bloquer les images distantes**, activé au départ : un bandeau propose d'afficher les images d'un e-mail, ou toujours celles de son expéditeur.
- Un lien qui affiche une adresse et en ouvre une autre demande confirmation. Au survol, on voit l'adresse réelle.
- Si la réponse doit partir ailleurs qu'à l'expéditeur affiché, le champ de réponse le dit.
- Un message qui porte mon adresse sans être parti de mon compte se range à gauche, avec une mention.
- Le nom d'une pièce jointe perd ses caractères invisibles. Un programme s'enregistre, mais ne s'ouvre pas depuis Pli.
- Un e-mail fabriqué pour figer l'app est lu en un temps borné. `Tests/PliKitTests/SafetyTests.swift` garde les cas connus.

## Trier au clavier

**Les touches visent la ligne sous la souris**, sans qu'on ait à cliquer (`App/RowKeys.swift`). Elles valent pour les discussions, les personnes et les tâches du Dashboard, la liste À faire, les brouillons et les contacts, où elles portent sur tous nos échanges. La ligne visée est celle qui s'éclaire, et elle seule. Quand elle s'en va, la suivante s'éclaire à sa place : E, E, E range sans bouger la souris. Rien d'éclairé, elles visent l'e-mail ouvert ; plusieurs lignes choisies, la sélection. ↑, ↓, J, K et ⌘A éteignent la ligne jusqu'au prochain mouvement de la souris. Dans un champ, une lettre reste une lettre.

**Archiver, c'est avoir fini** : ce qui n'était pas lu le devient, et « Annuler » rend l'état exact (`Mailbox.shelve`). Deux exceptions : un e-mail mis de côté pour un autre jour garde le sien, et une réponse arrivée entre-temps reste non lue dans Inbox.

Clique sur une discussion puis utilise Maj avec ↑ ou ↓ pour étendre la sélection. ⌘ clic ajoute ou retire une ligne et ⌘A sélectionne ce que la liste montre, puis « Tout sélectionner dans Inbox » va jusqu’au bout, comme dans Gmail ; pour les brouillons, « Sélectionner les 200 brouillons ». À partir de 50 discussions, archiver ou jeter demande confirmation. E archive la sélection en une fois. ⌘Z annule le geste. Après un tri groupé, les autres discussions restent fermées.

| Touche dans la liste | Action |
| --- | --- |
| ↓ ou J, ↑ ou K | Passer à la discussion suivante ou précédente |
| M | Marquer la sélection comme lue, ou non lue si tout est déjà lu |
| U | Marquer comme non lu |
| L | Gérer les libellés de la sélection |
| T | Faire une tâche de la discussion, ou une par discussion sélectionnée |
| B | La même chose, avec une date : l'e-mail revient ce jour-là |
| 2 | Pendant le tri, se donner 2 minutes |
| ⌫ | Mettre à la corbeille |
| Espace | Voir en grand l'e-mail sous la souris, puis revenir |
| R ou Entrée | Répondre à la discussion ouverte |
| Échap | Quitter le champ de réponse, ou refermer la discussion |
| ? ou ⌘/ | Afficher les raccourcis |

Un clic dans le champ de réponse permet aussi d'écrire. Les lettres saisies dans un champ ne déclenchent aucune action de tri.

## Revenir en arrière

Le bouton « retour » de la souris, son voisin « avancer », et **Présentation > Retour** ou **Avancer** (`Sources/Pli/App/SideButtons.swift`). Retour referme d'abord ce qui est posé devant : carte, filtres, volet ou tiroir. Il remonte ensuite les écrans vus. Une carte qu'on remplit reste ouverte. Une vue qui se referme avec « retour » le dit avec `.goesBack`. Le chemin, dans `Sources/PliKit/Rules/Trail.swift`, saute une discussion rangée depuis. Quand une discussion occupe toute la fenêtre, on revient à ce qu'elle cachait ; à côté de la liste, à la discussion d'avant.

## E-mails et règles

Dans la discussion, un e-mail mis en page n'est qu'un aperçu. Espace ouvre en grand celui qui est sous la souris, dans une carte posée sur la fenêtre (`Sources/Pli/Main/Modal.swift`), et Espace la referme, comme Coup d'œil. L'icône en haut à droite de l'e-mail fait pareil, un clic à côté ou Échap referme aussi. Libellés, raccourcis et règles utilisent la même carte.

« Créer une règle… » (clic droit, bouton Règle ou e-mail ouvert) range tout seul les prochains e-mails d'un expéditeur. C'est un filtre du compte Gmail : il agit aussi quand Pli est fermé, et « Annuler » le supprime.

## Scripts

| Commande | Rôle |
| --- | --- |
| `scripts/typecheck.sh` | Vérifie le code en quelques secondes. |
| `scripts/check.sh` | Compile et lance les essais. |
| `scripts/release.sh` | Prépare une version à donner et son flux de mises à jour. |
| `scripts/build-app.sh debug` | Assemble l'app d'essai, avec ses propres réglages, dans `build/debug`. |
| `scripts/pilote.sh` | Pilote l'app d'essai en arrière-plan et prend des photos. |
| `scripts/pilote.sh dis "avance 2"` | Dans la démo, avance l'horloge de deux jours, pour voir revenir un e-mail. |
| `scripts/pilote.sh dis rappels` | Dans la démo, montre la fausse app Rappels. `rappels coche Titre`, `efface Titre` ou `humeur refuse` la changent. |
| `scripts/pilote.sh dis "mesure 310 150"` | Dans la démo, clique à ces coordonnées et relève pendant 1,4 seconde la position et la hauteur du contenu, puis de chaque ligne visible, sans enregistrer le texte. |
