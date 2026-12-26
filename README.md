# Pli

**Traite tes e-mails Gmail plus vite, et avec plaisir.** Pli est une app Mac. Tu ouvres une personne, pas un fil : tous les échanges avec quelqu'un s'enchaînent en bulles, et les objets des e-mails deviennent des repères dans la discussion. Son code est public.

![L'app Mac de Pli avec la boîte de démonstration : les dossiers, la liste des personnes et une discussion ouverte en bulles](public/mac/ouverture.webp)

*In English: Pli is an open source Mac app that turns Gmail into a chat app. Your mail goes from Gmail to your Mac, with no server in between and no tracking. There is no download yet. The interface is in French for now.*

## Où en est l'app

L'app est écrite en Swift, pour macOS 14 et plus récent. Elle n'a été essayée que sur macOS 27.

- Elle marche avec la boîte de démonstration. Les essais avec un vrai compte Gmail viennent de commencer.
- **Il n'y a pas encore de téléchargement.** Il reste à la faire signer par Apple et valider par Google.
- Une version prête à ouvrir est prévue, payée une seule fois. Elle n'est pas encore en vente.
- Si tu sais te servir de Xcode, tu peux l'assembler toi-même, gratuitement : [le code et le mode d'emploi](https://github.com/liliansev/pli/tree/claude/mac/mac).

Pli est sur Mac pour le moment, pas sur téléphone.

## Ce que Pli sait faire

- **Discuter** : réponses dans le bon fil, à tous ou en privé, réactions emoji, pièces jointes, brouillons, annulation d'envoi.
- **Voir ce qui reste** : l'accueil montre les questions auxquelles tu n'as pas répondu, les tiennes restées sans réponse et les rappels revenus. « Me le rappeler » met une discussion de côté jusqu'à une date.
- **Aller plus vite** : ce qui prend moins de deux minutes se règle tout de suite, avec un compteur autour de l'avatar. Les questions courtes sont repérées, et « Tes records » garde tes progrès, comparés à toi seul, sur ton Mac.
- **Vider sa boîte** : « Faire le tri » montre une discussion à la fois, jusqu'à la dernière. « Repartir à neuf » archive ce qui a vieilli, sans rien supprimer, et garde les questions sans réponse, les favoris et les rappels.
- **Noter ce qu'il reste à faire** : un e-mail devient une tâche, gardée dans la liste « À faire ». Une option, encore à l'essai, la recopie dans l'app Rappels d'Apple.
- **Trier** : les personnes d'un côté, les newsletters, reçus et alertes de l'autre, à archiver d'un coup ou à quitter en se désabonnant. Archives, favoris, libellés, spam, corbeille, et des règles qui rangent à ta place.
- **Retrouver** : la recherche de Gmail, avec le mot trouvé surligné, et un volet qui réunit les pièces jointes de chaque discussion.
- **Filtrer** : non lus, à répondre, en attente de réponse, pièce jointe, type de correspondant, date, libellés, mots. Un filtre utile se garde comme vue, à côté des dossiers.
- **Régler** : signature, réponse d'absence, blocage des images distantes, trois thèmes, trois affichages de la liste, clair et sombre.

## Limites

Google n'ouvre ni la mise en attente ni l'envoi programmé aux autres applications. Les rappels de Pli restent donc sur ton Mac, et l'envoi programmé n'existe pas. Pli gère une boîte à la fois.

## Tes données

Tes e-mails vont de Gmail à ton Mac, sans serveur de Pli entre les deux. L'app garde une copie des trois derniers mois sur ton Mac, et range l'accès à Gmail dans le Trousseau. Quand tu te déconnectes, les deux sont effacés.

## Ce dépôt

La branche `main` et ce dossier contiennent le site et la démonstration dans le navigateur. L'app Mac avance dans [son propre dossier](https://github.com/liliansev/pli/tree/claude/mac/mac).

La démonstration vient d'une version web de Pli, en pause. Son code reste là, avec [son guide](docs/installation.md), mais elle n'avance plus. Son écran est un peu différent de celui de l'app Mac.

Pour lancer le site et la démo, il faut [Node.js](https://nodejs.org) 20 ou plus récent et [pnpm](https://pnpm.io/fr/installation) :

```bash
git clone https://github.com/liliansev/pli.git
cd pli
pnpm install
pnpm dev
```

Ouvre ensuite http://localhost:3000. La boîte de la démo est celle d'une personne inventée, et aucun e-mail n'est vraiment envoyé.

| Dossier | Contenu |
| --- | --- |
| `app/(site)` | Page d'accueil, confidentialité, conditions |
| `components/site` | Les morceaux de ces pages |
| `lib/site.ts` | Nom et liens |
| `lib/offer.ts` | Prix, durées et adresse de paiement, vide pour l'instant |
| `public/mac` | Les captures de l'app Mac |
| `app/app`, `components/mail` | La démonstration, et la version web en pause |
| `app/api`, `lib/gmail`, `lib/mail` | Ce qui les fait marcher, dont la fausse boîte |

Le site est en Next.js 15, TypeScript, Tailwind CSS 4 et shadcn/ui. `PRODUCT.md` et `DESIGN.md` expliquent les choix de produit et de design.

## Participer

Les [rapports de bug et les idées](https://github.com/liliansev/pli/issues) sont bienvenus. Avant de proposer du code, lance `pnpm typecheck` et `pnpm build`, et essaie ton changement sur ordinateur et sur téléphone.

Une faille de sécurité ? Ne l'écris pas dans un ticket public : utilise le [signalement privé](https://github.com/liliansev/pli/security/advisories/new).

## Licence

[AGPL-3.0](LICENSE). Tu peux utiliser, modifier et redistribuer Pli. Si tu proposes une version modifiée en ligne, tu dois en publier le code.

Les photos de la démo viennent d'Unsplash, via Lorem Picsum : André Spieker (chien), Galymzhan Abdugalimov (bureau), Wolfgang Lutz (montagne), Roberto Nickson (plage), Kevin Young (ville) et veeterzy (table). Les personnes et les entreprises de la démo sont inventées.

Pli est indépendant de Google. Gmail et Google Workspace sont des marques de Google LLC.
