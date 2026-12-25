# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

Ce dépôt sert le site public et la démonstration dans le navigateur. Le produit, lui, est une app Mac native.

## Cap
Décidé le 25 décembre 2026 : une app Mac native et une page d'accueil, rien d'autre pour le moment. L'app web est en pause : on garde son code, on ne travaille plus ses écrans, et le site ne propose ni de s'y connecter ni de l'installer. Elle sert seulement de démonstration.

## Stack
- App Mac (dossier `mac`, branche `claude/mac`) : Swift et SwiftUI, macOS 14 au minimum, aucune dépendance. Elle parle directement à Gmail.
- Site et démonstration : Next.js 15 (App Router), TypeScript strict, Tailwind v4, shadcn/ui. La version web en pause utilise aussi Better Auth (session chiffrée en cookie) et TanStack Query, sans base de données.

Gmail est la seule source de vérité.

## Users
Des personnes qui vivent dans leurs e-mails toute la journée, sur Mac, et qui ne supportent plus l'interface de Gmail. Elles découvrent souvent le site depuis leur téléphone.

## Product Purpose
Gérer sa boîte Gmail comme une messagerie : on ouvre une personne, pas un fil. Réussi quand on ne rouvre plus Gmail.

## Positioning
Une discussion = un correspondant. Tous ses échanges s'enchaînent en bulles, les sujets deviennent des repères dans le fil.

## Capabilities and Constraints
- Couvre l'API Gmail utile à un client mail : discussions, messages, envoi, brouillons, libellés, pièces jointes, recherche, spam, corbeille, historique, réponse d'absence, signature, filtres, réactions emoji.
- L'API Gmail n'expose ni la mise en attente (snooze) ni l'envoi programmé : ne pas les simuler sans le dire.
- Choix par défaut : regroupement par personne par défaut (un réglage permet « par sujet »), trois affichages de la liste (Confort, Compact et Zen), interface en français.

- Trajet des e-mails : Gmail, puis le Mac. Aucun serveur de Pli.
- Une seule boîte à la fois.

## Prix
L'app Mac est gratuite et son code est public (AGPL-3.0). Aucune autre offre, aucun prix à venir annoncé. `/tarifs` renvoie vers l'accueil.

## Téléchargement
Pas encore : il manque la signature Apple et la validation Google. Le site le dit tel quel, sans bouton « Télécharger ». Le jour venu, il suffit de remplir `MAC_DOWNLOAD_URL` dans `lib/site.ts` : le bouton principal devient « Télécharger pour Mac ». D'ici là, le bouton principal est « Essayer la démo », suivi de « Voir le code ».

## Brand Commitments
Interface « à la WhatsApp ou Telegram », « belle ». Le site doit être parfait sur téléphone.

## Evidence on Hand
Aucune donnée réelle. La démo et les captures utilisent des personnes et entreprises fictives, présentées comme telles.

## Product Principles
1. Le geste de messagerie d'abord, la mécanique e-mail en second plan mais jamais cachée.
2. Chaque action s'affiche tout de suite et s'annule.
3. Rien d'irréversible sans confirmation.
4. Le site n'annonce que ce que l'app Mac sait déjà faire.
