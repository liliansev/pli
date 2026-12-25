# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack
Next.js 15 (App Router), TypeScript strict, Tailwind v4, shadcn/ui, Better Auth sans base de données (session chiffrée en cookie), TanStack Query. Aucune base : Gmail est la seule source de vérité.

## Users
Des personnes qui vivent dans leurs e-mails toute la journée, au bureau et sur téléphone, et qui ne supportent plus l'interface de Gmail. Et des équipes sous Google Workspace qui veulent garder leurs données sur leur serveur.

## Product Purpose
Gérer sa boîte Gmail comme une messagerie : on ouvre une personne, pas un fil. Réussi quand on ne rouvre plus Gmail.

## Positioning
Une discussion = un correspondant. Tous ses échanges s'enchaînent en bulles, les sujets deviennent des repères dans le fil.

## Capabilities and Constraints
- Couvre l'API Gmail utile à un client mail : discussions, messages, envoi, brouillons, libellés, pièces jointes, recherche, spam, corbeille, historique, réponse d'absence, signature, filtres, réactions emoji.
- L'API Gmail n'expose ni la mise en attente (snooze) ni l'envoi programmé : ne pas les simuler sans le dire.
- Choix par défaut : regroupement par personne par défaut (un réglage permet « par sujet »), liste en affichage Confort (Compact et Zen au choix), interface en français.

## Offres
Logiciel libre (AGPL-3.0). Trois offres, source unique dans `lib/offers.ts` : Libre (gratuit, à installer), Hébergé (9 € par mois et par compte Gmail connecté, ouvert seulement après la validation de Google), Équipe (installation sur le serveur de l'entreprise, prix unique). Les trois offres sont sur l'accueil et sur `/tarifs`, la comparaison ligne par ligne seulement sur `/tarifs`.

L'app Mac est gratuite : première version, code public, sans téléchargement. Le site le dit tel quel, sans bouton « Télécharger », tant qu'il n'y a pas de version signée.

## Brand Commitments
Interface « à la WhatsApp ou Telegram », « belle », « mobile friendly ».

## Evidence on Hand
Aucune donnée réelle. La démo utilise des personnes et entreprises fictives, présentées comme telles.

## Product Principles
1. Le geste de messagerie d'abord, la mécanique e-mail en second plan mais jamais cachée.
2. Chaque action s'affiche tout de suite et s'annule.
3. Rien d'irréversible sans confirmation.
4. Le téléphone n'est pas une version réduite.
