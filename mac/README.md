# Pli pour Mac

La boîte Gmail comme une messagerie, en Swift et SwiftUI (AppKit là où il le faut). Aucune dépendance.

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
- Une copie locale des messages permet d'ouvrir la boîte tout de suite.
- `open build/Pli.app --args -lectureSeule YES` ouvre une vraie boîte sans pouvoir la modifier.

## macOS 14 au minimum

L'interface repose sur Observation, arrivé avec macOS 14. Remonter plus haut écarterait des Mac sans rien apporter. L'app n'a été essayée que sur macOS 27.

## Organisation

| Dossier | Contenu |
| --- | --- |
| `Sources/PliKit` | Le moteur : Gmail, connexion, copie locale, regroupement, démo. Sans interface. |
| `Sources/Pli` | L'app : fenêtres, menus, thèmes, réglages. |
| `Tests/PliKitTests` | Les essais du moteur. |
| `Resources` | Icône, droits du bac à sable, Info.plist. |

Affichages (Confort, Compact, Zen), thèmes (Postal, Sapin, Figue) et tailles de texte sont définis dans `Sources/Pli/Look/Look.swift`.

## Personnes et notifications

La boîte de réception est séparée en deux : `Sources/PliKit/Rules/Shelf.swift` décide du côté. Dans l'ordre : le choix fait par clic droit, puis les newsletters et listes, puis les gens à qui on a déjà écrit, enfin les adresses automatiques et les catégories de Gmail. Rien n'est changé dans Gmail. Réglages > Général permet de tout remettre ensemble.

## Vues et filtres

Un filtre combine état, réponse attendue, expéditeur, date, libellés et mots. Gardé sous un nom, il devient une vue dans la barre latérale. À la différence d'un libellé, une vue ne colle rien sur les messages : les discussions y entrent et en sortent toutes seules. Gmail n'a pas cette notion, les vues sont donc gardées sur ce Mac, compte par compte.

Gmail cherche message par message. `Sources/PliKit/Store/Hunt.swift` demande donc une liste par critère, puis garde les fils présents dans toutes. Avant d'afficher « À répondre », « En attente de réponse » ou « Plus d'un mois », `Mailbox+Hunt.swift` vérifie qu'aucun autre fil avec la même personne ne dit le contraire. Tant que tout n'est pas lu, l'app affiche « 12+ » et propose « Chercher plus loin ».

Une action groupée ne touche que les sujets que la liste montrait. Sur une petite fenêtre, la barre latérale devient un tiroir.

## Trier au clavier

Clique sur une discussion puis utilise Maj avec ↑ ou ↓ pour étendre la sélection. ⌘ clic ajoute ou retire une ligne et ⌘A sélectionne les discussions chargées de la liste courante. E archive la sélection en une fois. ⌘Z annule le geste. Après un tri groupé, les autres discussions restent fermées.

| Touche dans la liste | Action |
| --- | --- |
| ↓ ou J, ↑ ou K | Passer à la discussion suivante ou précédente |
| M | Marquer la sélection comme lue, ou non lue si tout est déjà lu |
| U | Marquer comme non lu |
| L | Gérer les libellés de la sélection |
| ⌫ | Mettre à la corbeille |
| R ou Entrée | Répondre à la discussion ouverte |
| Échap | Quitter le champ de réponse ou désélectionner |
| ? ou ⌘/ | Afficher les raccourcis |

Un clic dans le champ de réponse permet aussi d'écrire. Les lettres saisies dans un champ ne déclenchent aucune action de tri.

## E-mails et règles

Dans la discussion, un e-mail mis en page n'est qu'un aperçu. L'icône en haut à droite l'ouvre en grand dans une carte posée sur la fenêtre (`Sources/Pli/Main/Modal.swift`) : un clic à côté ou Échap la referme. Libellés, raccourcis et règles utilisent la même carte.

« Créer une règle… » (clic droit, bouton Règle ou e-mail ouvert) range tout seul les prochains e-mails d'un expéditeur. C'est un filtre du compte Gmail : il agit aussi quand Pli est fermé, et « Annuler » le supprime.

## Scripts

| Commande | Rôle |
| --- | --- |
| `scripts/typecheck.sh` | Vérifie le code en quelques secondes. |
| `scripts/check.sh` | Compile et lance les essais. |
| `scripts/build-app.sh debug` | Assemble l'app d'essai, avec ses propres réglages, dans `build/debug`. |
| `scripts/pilote.sh` | Pilote l'app d'essai en arrière-plan et prend des photos. |
