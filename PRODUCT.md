# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

Ce dépôt sert le site public. Le produit, lui, est une app Mac native.

## Cap
Décidé le 25 décembre 2026 : une app Mac native et une page d'accueil, rien d'autre pour le moment. L'app web est en pause : on garde son code, on ne travaille plus ses écrans, et le site ne propose ni de s'y connecter ni de l'installer.

Décidé le 28 décembre 2026 : plus de démo sur le site. Elle montrait l'ancienne version web, qui ne ressemble plus à l'app. Une démo ne revient que si elle est à jour. En ligne, `/app` renvoie à l'accueil tant qu'aucune clé Google n'est réglée (`next.config.ts`).

## Stack
- App Mac (dossier `mac`, branche `main`) : Swift et SwiftUI, macOS 14 au minimum, Sparkle pour les mises à jour. Elle parle directement à Gmail.
- Site : Next.js 15 (App Router), TypeScript strict, Tailwind v4, shadcn/ui. La version web en pause utilise aussi Better Auth (session chiffrée en cookie) et TanStack Query, sans base de données.

Gmail est la seule source de vérité.

## Users
Des personnes qui vivent dans leurs e-mails toute la journée, sur Mac, et qui ne supportent plus l'interface de Gmail. Elles découvrent souvent le site depuis leur téléphone.

## Product Purpose
Gérer sa boîte Gmail comme une messagerie : on ouvre une personne, pas un fil. Réussi quand on ne rouvre plus Gmail.

La promesse de l'accueil : « Traite tes e-mails Gmail plus vite, et avec plaisir ». La vitesse et l'agrément d'abord, le comment ensuite. Aucun chiffre de gain de temps tant qu'il n'est pas mesuré. Dans l'ordre, on montre : une personne et tous ses échanges en bulles, « Faire le tri », les priorités d’Aujourd’hui où l’on répond sur place, l'e-mail qui devient une tâche et revient le bon jour, les contacts et leurs fichiers, puis les newsletters à part. Le compteur de deux minutes et « Ta semaine » suivent « Faire le tri » : ils montrent le plaisir. On ne se compare qu'à soi, jamais aux autres. « Copier pour mon IA » vient en complément : rien ne part tout seul, on le dit. Une IA ne lit la boîte que si la personne branche la sienne dans les réglages, ce qui est éteint au départ : ne jamais écrire « aucune IA » sans cette précision.

## Positioning
Une discussion = un correspondant. Tous ses échanges s'enchaînent en bulles, les sujets deviennent des repères dans le fil.

## Capabilities and Constraints
- Couvre l'API Gmail utile à un client mail : discussions, messages, envoi, brouillons, libellés, pièces jointes, recherche, spam, corbeille, historique, réponse d'absence, signature, filtres, réactions emoji.
- L'API Gmail n'expose ni la mise en attente (snooze) ni l'envoi programmé. L'app Mac garde donc les dates des tâches sur le Mac, avec une synchronisation facultative dans Rappels, et ramène l'e-mail quand elle est ouverte. Le site le dit. L'envoi programmé n'existe pas dans Pli.
- Choix par défaut : regroupement par personne par défaut (un réglage permet « par sujet »), trois affichages de la liste (Confort, Compact et Zen), interface en français.

- Trajet des e-mails : Gmail, puis le Mac. Aucun serveur de Pli.
- Une seule boîte à la fois.

## Prix
**Choisi le 26 décembre 2026 : 39 €, avec un an de mises à jour.** Un prix unique de téléchargement. Cela remplace « l'app Mac est gratuite ».

- On paie une fois et on garde l'app. Pas d'abonnement, pas de version limitée.
- 39 € TTC pour une personne, avec un an de nouveautés.
- Validés le 29 décembre 2026 : 2 Mac, le remboursement pendant 30 jours, et les deux points suivants.
- Après un an, la version qu'on a continue de marcher. Reprendre un an de nouveautés est facultatif, à 19 €, et rien n'est prélevé tout seul.
- Les réparations (faille de sécurité, changement chez Google qui casse l'app) sont gratuites au moins deux ans après l'achat.
- Si Google retirait l'accès à Gmail, aucune version de Pli ne lirait plus la boîte. Le site le dit.
- Le code reste public (AGPL-3.0). On peut assembler l'app gratuitement. Ce qui se vend : l'app prête à ouvrir, signée, qui se met à jour, et de l'aide. Le site le dit aussi.

Une seule source : `lib/offer.ts`. Le montant et chaque durée s'y changent en une ligne. `/tarifs` renvoie vers `/#prix`.

## Achat et téléchargement
Pas encore : il manque la signature Apple, la validation Google et un moyen de paiement. Le site le dit tel quel, sans faux bouton d'achat et sans demander d'e-mail. Le jour venu, il suffit de remplir `BUY_URL` dans `lib/offer.ts` : le bouton principal devient « Acheter Pli ». D'ici là, le seul bouton est « Voir le prix ».

## Brand Commitments
Interface « à la WhatsApp ou Telegram », « belle ». Le site doit être parfait sur téléphone.

## Evidence on Hand
Aucune donnée réelle. Les captures et les films utilisent des personnes et entreprises fictives, présentées comme telles.

## Product Principles
1. Le geste de messagerie d'abord, la mécanique e-mail en second plan mais jamais cachée.
2. Chaque action s'affiche tout de suite et s'annule.
3. Rien d'irréversible sans confirmation.
4. Le site n'annonce que ce que l'app Mac sait déjà faire. Une nouveauté y entre une fois décrite dans `mac/README.md`. La copie dans l'app Rappels d'Apple y est présentée comme « à l'essai » : elle n'a pas encore été essayée avec la vraie app. Le site ne la met pas en avant. Il ne vante pas non plus le désabonnement, jamais essayé sur une vraie newsletter.
