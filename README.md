# Pli

**Gmail, comme une messagerie.** Tu ouvres une personne, pas un fil : tous les échanges avec quelqu'un s'enchaînent en bulles, et les objets des e-mails deviennent des repères dans la discussion.

![Pli sur ordinateur : les dossiers, la liste des personnes et une discussion ouverte en bulles](public/apercu-ordinateur.webp)

*In English: Pli is an open source Gmail client that looks and feels like a chat app. No database, no tracking: your mail stays in Gmail. The interface is in French for now.*

## Essayer sans connecter ton Gmail

Il faut [Node.js](https://nodejs.org) 20 ou plus récent et [pnpm](https://pnpm.io/fr/installation).

Ouvre un terminal et colle ces lignes :

```bash
git clone https://github.com/liliansev/pli.git
cd pli
pnpm install
pnpm dev
```

Sans Git, télécharge le [dossier en ZIP](https://github.com/liliansev/pli/archive/refs/heads/main.zip), décompresse-le, puis lance `pnpm install` et `pnpm dev` depuis ce dossier.

Ouvre http://localhost:3000 et clique sur « Essayer la démo ». Tu arrives dans la boîte d'une personne inventée. Tout y marche, mais aucun e-mail n'est vraiment envoyé.

## Connecter ton Gmail

Il faut créer ta propre clé chez Google. C'est gratuit et ça prend une dizaine de minutes : [le guide, étape par étape](docs/installation.md).

## Ce que Pli sait faire

- **Discuter** : réponses dans le bon fil, réponse à tous ou en privé, réactions emoji, pièces jointes, transfert, brouillons, annulation d'envoi.
- **Trier** : archives, favoris, libellés et sous-libellés, lu et non lu, spam, corbeille, sélection multiple. Au pouce ou au clavier (`?` affiche les raccourcis).
- **Retrouver** : la recherche de Gmail, avec le passage trouvé surligné et la discussion ouverte au bon message.
- **Filtrer** : à répondre, en attente de réponse, pièce jointe, type de correspondant, date, libellés, mots. Un filtre utile se garde comme vue, à côté des dossiers.
- **Régler** : signature, réponse d'absence, règles, regroupement par personne ou par sujet, blocage des images distantes, clair et sombre.

## L'app Mac

Une première version gratuite pour macOS 14 et plus récent, écrite en Swift, avance dans [son propre dossier](https://github.com/liliansev/pli/tree/claude/mac/mac). Elle parle directement à Gmail, sans serveur. Elle marche avec la boîte de démonstration, les essais avec un vrai compte Gmail viennent de commencer, et il n'y a pas de téléchargement pour l'instant.

![L'app Mac de Pli, moitié en clair, moitié en sombre](public/apercu-mac.webp)

## Limites

Pli ne propose ni la mise en attente ni l'envoi programmé : Google ne les ouvre pas aux autres applications. Il gère une boîte à la fois.

## Tes données

Gmail reste le seul endroit où tes messages sont enregistrés. Le serveur de Pli les met en forme au passage, sans base de données. Ton navigateur garde une copie de ce que tu as ouvert, effacée à la déconnexion. La session et l'accès Google sont dans des cookies chiffrés.

## Sous le capot

Next.js 15, TypeScript, Tailwind CSS 4, shadcn/ui, Better Auth et TanStack Query.

| Dossier | Contenu |
| --- | --- |
| `app/(site)` | Page d'accueil, tarifs, confidentialité, conditions |
| `app/app` | La messagerie |
| `app/api` | Le passage vers l'API Gmail |
| `components/mail` | Les écrans de la messagerie |
| `lib/gmail` | Lecture et écriture des e-mails, et la fausse boîte de la démo |
| `lib/mail` | Regroupement par personne, copie locale, envois en attente |
| `lib/pace.ts` | Respect des limites de débit de Gmail |

`PRODUCT.md` et `DESIGN.md` expliquent les choix de produit et de design.

## Participer

Les [rapports de bug et les idées](https://github.com/liliansev/pli/issues) sont bienvenus. Avant de proposer du code, lance `pnpm typecheck` et `pnpm build`, et essaie ton changement dans la démo, sur ordinateur et sur téléphone.

Une faille de sécurité ? Ne l'écris pas dans un ticket public : utilise le [signalement privé](https://github.com/liliansev/pli/security/advisories/new).

## Licence

[AGPL-3.0](LICENSE). Tu peux utiliser, modifier et redistribuer Pli. Si tu proposes une version modifiée en ligne, tu dois en publier le code.

Les photos de la démo viennent d'Unsplash, via Lorem Picsum : André Spieker (chien), Galymzhan Abdugalimov (bureau), Wolfgang Lutz (montagne), Roberto Nickson (plage), Kevin Young (ville) et veeterzy (table). Les personnes et les entreprises de la démo sont inventées.

Pli est indépendant de Google. Gmail et Google Workspace sont des marques de Google LLC.
