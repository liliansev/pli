# Pli

**Traite tes e-mails Gmail plus vite, et avec plaisir.** Pli est une app Mac, avec sa version iPhone. Tu ouvres une personne, pas un fil : tous les échanges avec quelqu'un s'enchaînent en bulles, et les objets des e-mails deviennent des repères dans la discussion. Son code est public.

**[Voir la page de Pli](https://pli.liliancode.fr)**

![L'app Mac de Pli avec la boîte de démonstration : les dossiers, la liste des personnes et une discussion ouverte en bulles](public/mac/repondre.webp)

*In English: Pli is an open source app for Mac and iPhone that turns Gmail into a chat app. Your mail goes from Gmail to your device, with no server in between and no tracking. There is no download yet. The interface is in French for now.*

## Où en est l'app

L'app est écrite en Swift, pour macOS 14 et plus récent. Elle n'a été essayée que sur macOS 27.

- Elle marche, et on l'essaie sur un vrai compte Gmail. D'autres suivront.
- **Il n'y a pas encore de téléchargement.** Il reste à la faire signer par Apple et valider par Google.
- Une version prête à ouvrir est prévue, payée une seule fois. Elle n'est pas encore en vente.
- Si tu sais te servir de Xcode, tu peux l'assembler toi-même, gratuitement : [le mode d'emploi](mac/README.md).

La version iPhone demande iOS 26 et s'assemble aussi avec Xcode. Elle n'est pas distribuée.

## Assembler les apps

- [Pli pour Mac](mac/README.md) fonctionne à partir de macOS 14. Depuis le dossier `mac/`, lance `sh scripts/build-app.sh` puis ouvre `build/Pli.app`.
- [Pli pour iPhone](ios/Pli.xcodeproj) fonctionne à partir d’iOS 26. Ouvre le projet dans Xcode, choisis le schéma Pli et un simulateur iPhone. Pour une compilation en ligne de commande, lance `sh scripts/build.sh` depuis `ios/`.
- [Le moteur commun](mac/Sources/PliKit) gère Gmail, la copie locale, le tri et les brouillons. Lance `swift test` depuis `mac/` pour vérifier son fonctionnement.

Sans identifiants Google, les deux apps proposent une boîte de démonstration. Sur iPhone, touche **Envoyer** pour répondre ou maintiens le bouton pour choisir **Envoyer et archiver**. Sur Mac, les autres choix sont disponibles par clic droit ou depuis le menu d’envoi. En mode tri, le bouton indique quand il archive aussi la discussion.

## Ce que Pli sait faire

- **Discuter** : une personne, tous ses sujets en bulles, chacun sous son étiquette. Signatures et longs messages se replient. « Envoyer » garde la discussion dans Inbox. Pendant le tri, « Envoyer et archiver » ouvre la suite. Réactions emoji, pièces jointes, brouillons, annulation d'envoi.
- **Voir ce qui reste** : dans « Aujourd’hui », l’onglet « Priorités » regroupe les questions, les relances et les tâches. Tu peux répondre sur place. L’onglet « Statistiques » montre les e-mails reçus et traités et le bilan de la semaine.
- **Aller plus vite** : pendant le tri, ce qui prend moins de deux minutes se règle tout de suite, avec un compteur autour de l'avatar. Les questions courtes sont repérées.
- **Vider sa boîte** : « Faire le tri » montre une discussion à la fois, jusqu'à la dernière. « Repartir à neuf » archive ce qui a vieilli, sans rien supprimer, et garde les questions sans réponse, les favoris et les choses à faire.
- **Noter ce qu'il reste à faire** : un e-mail devient une tâche. Avec une date, il quitte Inbox et revient ce jour-là. « Copier pour mon IA » prépare la tâche et son échange, à coller où tu veux : Pli n'envoie rien. Une option, encore à l'essai, recopie la liste dans l'app Rappels d'Apple.
- **Trier** : les personnes d'un côté, les newsletters, reçus et alertes de l'autre, à archiver d'un coup ou à quitter en se désabonnant. Archives, favoris, libellés, spam, corbeille, et des règles qui rangent à ta place.
- **Retrouver** : la recherche de Gmail, avec le mot trouvé surligné. Dans Contacts, tous les échanges avec une personne, et ses fichiers à côté.
- **Filtrer** : non lus, à répondre, en attente de réponse, pièce jointe, type de correspondant, date, libellés, mots. Un filtre utile se garde comme vue, à côté des dossiers.
- **Régler** : signature, réponse d'absence, blocage des images distantes, trois thèmes, trois affichages de la liste, clair et sombre.

## Limites

Google n'ouvre ni la mise en attente ni l'envoi programmé aux autres applications. Sur Mac, Pli doit être ouvert pour ramener l’e-mail à la date choisie. Tu peux synchroniser les tâches avec Rappels. Pli ne programme pas les envois. Pli gère une boîte à la fois.

## Tes données

Tes e-mails vont de Gmail à ton Mac, sans serveur de Pli entre les deux. L'app garde une copie des trois derniers mois sur ton Mac, et range l'accès à Gmail dans le Trousseau. Quand tu te déconnectes, les deux sont effacés.

## Ce dépôt

La branche `main` réunit tout : l'app Mac et le moteur commun dans [`mac/`](mac/README.md), l'app iPhone dans `ios/`, et à la racine le site avec une ancienne version web de Pli.

Cette version web est en pause et ne ressemble plus à l'app Mac. Le site n'y mène plus. Son code reste là, avec [son guide](docs/installation.md).

Pour lancer le site, il faut [Node.js](https://nodejs.org) 20 ou plus récent et [pnpm](https://pnpm.io/fr/installation) :

```bash
git clone https://github.com/liliansev/pli.git
cd pli
pnpm install
pnpm dev
```

Ouvre ensuite http://localhost:3000. L'ancienne version web est à l'adresse http://localhost:3000/app, avec la boîte d'une personne inventée : aucun e-mail n'est vraiment envoyé. Une fois le site construit pour être mis en ligne, cette adresse renvoie à l'accueil, sauf si tu as réglé une clé Google.

Pour mettre le site en ligne, `Dockerfile` en fait une image. Aucune clé n'est nécessaire, seulement l'adresse publique :

```bash
docker build --build-arg SITE_URL=https://exemple.fr -t pli-site .
```

| Dossier | Contenu |
| --- | --- |
| `app/(site)` | Page d'accueil, confidentialité, conditions |
| `components/site` | Les morceaux de ces pages |
| `lib/site.ts` | Nom et liens |
| `lib/offer.ts` | Prix, durées et adresse de paiement, vide pour l'instant |
| `public/mac` | Les captures de l'app Mac |
| `app/app`, `components/mail` | La version web en pause, et sa boîte d'essai |
| `app/api`, `lib/gmail`, `lib/mail` | Ce qui la fait marcher |

Le site est en Next.js 15, TypeScript, Tailwind CSS 4 et shadcn/ui. `PRODUCT.md` et `DESIGN.md` expliquent les choix de produit et de design.

## Participer

Les [rapports de bug et les idées](https://github.com/liliansev/pli/issues) sont bienvenus. Avant de proposer du code, lance `pnpm typecheck` et `pnpm build`, et essaie ton changement sur ordinateur et sur téléphone.

Une faille de sécurité ? Ne l'écris pas dans un ticket public : utilise le [signalement privé](https://github.com/liliansev/pli/security/advisories/new).

## Licence

[AGPL-3.0](LICENSE). Tu peux utiliser, modifier et redistribuer Pli. Si tu proposes une version modifiée en ligne, tu dois en publier le code.

Les photos de la boîte d'essai viennent d'Unsplash, via Lorem Picsum : André Spieker (chien), Galymzhan Abdugalimov (bureau), Wolfgang Lutz (montagne), Roberto Nickson (plage), Kevin Young (ville) et veeterzy (table). Les personnes et les entreprises qu'on y voit sont inventées.

Pli est indépendant de Google. Gmail et Google Workspace sont des marques de Google LLC.
