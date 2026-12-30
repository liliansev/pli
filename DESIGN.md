---
name: Pli
description: Gmail lu comme une messagerie, posé sur la doublure d'une enveloppe.
colors:
  signal: "oklch(0.86 0.17 92)"
  mine: "oklch(0.91 0.125 95)"
  primary: "oklch(0.36 0.12 264)"
  sidebar: "oklch(0.29 0.085 266)"
  star: "oklch(0.55 0.125 65)"
  destructive: "oklch(0.53 0.2 25)"
  background: "oklch(0.995 0.002 255)"
  chat: "oklch(0.935 0.02 258)"
  lining: "oklch(0.8 0.055 260 / 0.42)"
  bubble: "oklch(1 0 0)"
  foreground: "oklch(0.24 0.045 265)"
  muted-foreground: "oklch(0.49 0.032 262)"
  muted: "oklch(0.96 0.01 260)"
  accent: "oklch(0.948 0.017 262)"
  secondary: "oklch(0.95 0.014 262)"
  border: "oklch(0.905 0.014 262)"
  input: "oklch(0.87 0.02 262)"
  ring: "oklch(0.55 0.13 264)"
  popover: "oklch(1 0 0)"
  signal-foreground: "oklch(0.27 0.07 266)"
  mine-foreground: "oklch(0.26 0.05 75)"
  mine-muted: "oklch(0.44 0.06 80)"
  primary-foreground: "oklch(0.99 0.004 255)"
  secondary-foreground: "oklch(0.3 0.07 265)"
  sidebar-foreground: "oklch(0.9 0.025 262)"
  sidebar-accent: "oklch(0.36 0.09 266)"
  sidebar-accent-foreground: "oklch(0.99 0.004 255)"
  sidebar-border: "oklch(0.38 0.08 266)"
  sidebar-primary: "oklch(0.87 0.16 92)"
  sidebar-primary-foreground: "oklch(0.27 0.07 266)"
  signal-dark: "oklch(0.86 0.15 92)"
  mine-dark: "oklch(0.43 0.08 90)"
  primary-dark: "oklch(0.83 0.065 262)"
  sidebar-dark: "oklch(0.17 0.03 264)"
  star-dark: "oklch(0.82 0.15 85)"
  destructive-dark: "oklch(0.72 0.17 24)"
  background-dark: "oklch(0.21 0.025 264)"
  chat-dark: "oklch(0.18 0.026 264)"
  lining-dark: "oklch(0.36 0.045 264 / 0.42)"
  bubble-dark: "oklch(0.29 0.03 264)"
  foreground-dark: "oklch(0.95 0.01 260)"
  muted-foreground-dark: "oklch(0.73 0.025 262)"
  muted-dark: "oklch(0.27 0.026 264)"
  accent-dark: "oklch(0.31 0.035 264)"
  secondary-dark: "oklch(0.3 0.03 264)"
  border-dark: "oklch(0.33 0.028 264)"
  input-dark: "oklch(0.4 0.032 264)"
  ring-dark: "oklch(0.72 0.1 262)"
  popover-dark: "oklch(0.26 0.03 264)"
  signal-foreground-dark: "oklch(0.25 0.06 266)"
  mine-foreground-dark: "oklch(0.98 0.02 95)"
  mine-muted-dark: "oklch(0.87 0.04 92)"
  primary-foreground-dark: "oklch(0.22 0.05 266)"
  secondary-foreground-dark: "oklch(0.95 0.01 260)"
  sidebar-foreground-dark: "oklch(0.84 0.02 262)"
  sidebar-accent-dark: "oklch(0.26 0.035 264)"
  sidebar-accent-foreground-dark: "oklch(0.98 0.006 260)"
  sidebar-border-dark: "oklch(0.27 0.03 264)"
  sidebar-primary-dark: "oklch(0.86 0.15 92)"
  sidebar-primary-foreground-dark: "oklch(0.25 0.06 266)"
typography:
  hero:
    fontFamily: "Wix Madefor Display, sans-serif"
    fontSize: "clamp(2.75rem, 6.6vw + 0.6rem, 6rem)"
    fontWeight: 800
    letterSpacing: "-0.035em"
  question:
    fontFamily: "Wix Madefor Display, sans-serif"
    fontSize: "clamp(1.5rem, 2.2vw + 0.9rem, 2.5rem)"
    fontWeight: 700
  lead:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "clamp(1.0625rem, 0.5vw + 0.95rem, 1.3125rem)"
    fontWeight: 500
  headline:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "1.375rem"
    fontWeight: 700
    letterSpacing: "-0.025em"
  title:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "0.9375rem"
    fontWeight: 500
    lineHeight: "1.5rem"
  body:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "0.9375rem"
    fontWeight: 400
    lineHeight: 1.45
  body-secondary:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: "1.25rem"
  field:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: "1.5rem"
  label:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 500
  meta:
    fontFamily: "Wix Madefor Text, sans-serif"
    fontSize: "0.6875rem"
    fontWeight: 400
rounded:
  tail: "4.8px"
  sm: "7.2px"
  md: "9.6px"
  lg: "12px"
  xl: "16.8px"
  bubble: "18px"
  2xl: "21.6px"
  field: "22px"
  3xl: "26.4px"
  full: "9999px"
spacing:
  bubble-run: "2px"
  chip-gap: "6px"
  gutter: "12px"
  message-gap: "10px"
  bubble-x: "12px"
  chat-x: "24px"
components:
  button-write:
    backgroundColor: "{colors.sidebar-primary}"
    textColor: "{colors.sidebar-primary-foreground}"
    rounded: "{rounded.xl}"
    height: "44px"
  button-write-floating:
    backgroundColor: "{colors.signal}"
    textColor: "{colors.signal-foreground}"
    rounded: "{rounded.2xl}"
    size: "56px"
  button-send:
    backgroundColor: "{colors.signal}"
    textColor: "{colors.signal-foreground}"
    rounded: "{rounded.full}"
    size: "44px"
  button-send-disabled:
    backgroundColor: "{colors.muted}"
    textColor: "{colors.muted-foreground}"
    rounded: "{rounded.full}"
    size: "44px"
  button-default:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primary-foreground}"
    rounded: "{rounded.lg}"
    height: "36px"
    padding: "0 14px"
  button-outline:
    backgroundColor: "{colors.background}"
    textColor: "{colors.foreground}"
    rounded: "{rounded.lg}"
    height: "36px"
    padding: "0 14px"
  bubble-mine:
    backgroundColor: "{colors.mine}"
    textColor: "{colors.mine-foreground}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
  bubble-received:
    backgroundColor: "{colors.bubble}"
    textColor: "{colors.foreground}"
    typography: "{typography.body}"
    rounded: "{rounded.bubble}"
  filter:
    backgroundColor: "{colors.muted}"
    textColor: "{colors.muted-foreground}"
    rounded: "{rounded.full}"
    height: "32px"
    padding: "0 14px"
  filter-active:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.primary-foreground}"
    rounded: "{rounded.full}"
    height: "32px"
    padding: "0 14px"
  filter-active-dark:
    backgroundColor: "{colors.foreground-dark}"
    textColor: "{colors.background-dark}"
    rounded: "{rounded.full}"
  badge-unread:
    backgroundColor: "{colors.signal}"
    textColor: "{colors.signal-foreground}"
    rounded: "{rounded.full}"
    height: "20px"
  folder-active:
    backgroundColor: "{colors.sidebar-accent}"
    textColor: "{colors.sidebar-accent-foreground}"
    rounded: "{rounded.xl}"
    height: "40px"
  conversation-row-active:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.foreground}"
    height: "84px"
    padding: "0 12px"
  field-message:
    backgroundColor: "{colors.muted}"
    textColor: "{colors.foreground}"
    typography: "{typography.field}"
    rounded: "{rounded.field}"
    padding: "10px 48px 10px 16px"
---

# Design System: Pli

## Overview

**Creative North Star: "L'enveloppe de sécurité"**

Pli lit Gmail comme une messagerie, et sa matière est le courrier papier. Chaque discussion est posée sur la doublure imprimée d'une enveloppe : un motif fin, répété, choisi selon le correspondant. Ce que je reçois est du papier blanc. Ce que j'écris est du papier jaune.

L'interface est dense et calme. Les commandes restent dans des bleus froids et neutres, avec une encre bleu nuit pour la colonne et les actions courantes. Le jaune postal est la seule couleur vive de la structure et il garde toujours le même sens. Les autres couleurs viennent du contenu : avatars, libellés Gmail, photos.

Le téléphone et l'ordinateur montrent les mêmes objets. La hauteur des lignes suit l'affichage choisi, pas l'appareil ; seules les cibles tactiles grandissent. Le mode sombre suit le système, sauf choix contraire dans les réglages : la nuit bleue remplace le papier, les bulles jaunes deviennent ocre foncé, et le motif reste visible.

**Key Characteristics:**
- Une doublure imprimée derrière chaque discussion, jamais un aplat nu.
- Un jaune à sens unique : moi, non lu, écrire, envoyer, la marque.
- Une seule famille de caractères, où la graisse fait la hiérarchie.
- Des avatars toujours ronds : logo, initiales, ou deux pastilles pour un groupe.
- Des surfaces plates, séparées par la teinte et le filet ; l'ombre va aux bulles et aux objets flottants.

## Colors

Une palette d'encre et de papier : des bleus froids autour de la teinte 262, réveillés par un seul jaune chaud autour de la teinte 92. Les valeurs sont en OKLCH, comme dans le code. Chaque couleur a sa version sombre, au même nom suivi de `-dark` dans l'en-tête.

### Primary
- **Jaune postal** (`signal`) : pastille de non-lus, repère « Nouveaux messages », bouton d'envoi, bouton pour écrire. Le texte posé dessus est toujours l'encre bleu nuit (`signal-foreground`), jamais du blanc.
- **Jaune de colonne** (`sidebar-primary`) : le même jaune, réglé pour le fond bleu nuit. Il porte le nom Pli, le bouton « Nouveau message » et le nombre de non-lus.
- **Papier jaune** (`mine`) : le fond de mes bulles et la lettre dans l'enveloppe des états vides. Texte brun (`mine-foreground`), heure et coche en brun pâli (`mine-muted`).

### Secondary
- **Encre bleu nuit** (`primary`) : en clair, filtre actif, bouton courant, case cochée, pastille de type de fichier. En sombre, le même jeton devient un bleu clair.
- **Encre de colonne** (`sidebar`) : la colonne des dossiers et le fond de l'écran d'accueil.

### Tertiary
- **Ambre favori** (`star`) : l'étoile pleine des favoris, et rien d'autre. Plus sombre et plus orangé que le jaune postal.
- **Rouge de rature** (`destructive`) : la mention « Brouillon : », les erreurs, les suppressions. En bouton, il s'écrit en rouge sur un voile rouge à 10 % (20 % en sombre), pas en aplat plein.

### Neutral
- **Blanc de page** (`background`) : liste, en-têtes, barre d'écriture, panneau d'infos.
- **Bleu de doublure** (`chat`) et **Encre de doublure** (`lining`) : le fond d'une discussion et son motif.
- **Papier blanc** (`bubble`) : bulles reçues, repères de jour et de sujet.
- **Papier flottant** (`popover`) : menus, fenêtres, tiroirs. Les notifications, elles, sont en encre de colonne avec leur action en jaune.
- **Encre de texte** (`foreground`) et **Encre pâlie** (`muted-foreground`) : texte courant, puis extraits, heures et adresses.
- **Gris de champ** (`muted`) : recherche, champ de message, filtre au repos, survol d'une ligne.
- **Bleu de sélection** (`accent`) : discussion ouverte, onglet actif, entrée de menu visée.
- **Filet** (`border`) et **Filet de champ** (`input`) : séparations d'un pixel et contours de champ.

Les avatars tirent leur teinte de l'adresse, parmi dix : 20, 50, 85, 130, 165, 200, 235, 265, 300, 340. En clair, le fond est `oklch(0.87 0.075 teinte)` et le texte `oklch(0.36 0.1 teinte)`. En sombre, `oklch(0.4 0.075 teinte)` et `oklch(0.92 0.05 teinte)`. Le nom d'un auteur dans un groupe reprend cette teinte, de même que les messages cités dans un e-mail complet. Les libellés gardent leur couleur Gmail.

### Named Rules
**Règle du jaune.** Le jaune sert seulement à mes bulles, au non-lu, à l'action d'écrire ou d'envoyer et à la marque. Test : si un élément jaune ne répond à aucun de ces quatre sens, il change de couleur.

**Règle de l'état neutre.** Un dossier, un onglet ou un filtre actif reste neutre. Dossier : bleu de colonne. Onglet : bleu de sélection. Filtre : encre bleu nuit en clair, blanc cassé sur nuit en sombre. En sombre, `primary` est un bleu clair, jamais le jaune : le jaune passe par `signal`, `mine` ou `sidebar-primary`.

**Règle des deux thèmes.** Une couleur nouvelle arrive avec ses deux valeurs, claire et sombre.

## Typography

**Display Font:** Wix Madefor Display, sur le site public seulement
**Body Font:** Wix Madefor Text (avec sans-serif)

**Character:** Une seule famille dans la messagerie, ronde et nette, lisible en petit. Elle est chargée avec le latin étendu. La hiérarchie vient de la graisse et de la teinte plus que de la taille : presque tout tient entre 11 et 22 px.

### Hierarchy
- **Headline** (700, 1.375rem, approche -0.025em) : le titre de la liste. « Pli » dans la colonne suit la même voix à 1.25rem.
- **Title** (500, 0.9375rem, 1.5rem) : le nom d'une discussion ; 700 quand elle contient du non-lu. Les titres de fenêtre et le nom dans l'en-tête montent à 1 ou 1.125rem.
- **Body** (400, 0.9375rem, 1.45) : le texte des bulles. Largeur bornée à 38rem sur ordinateur, à 86 % de la discussion sur téléphone.
- **Body secondary** (400, 0.875rem, 1.25rem) : sujet et extrait d'une ligne, adresses, aides. Le sujet passe à 600 en non-lu.
- **Field** (400, 1rem, 1.5rem) : champs de saisie au téléphone ; 0.875 ou 0.9375rem à partir de 768 px.
- **Label** (500, 0.75rem) : heures de la liste, jours, onglets du bas. L'intitulé « Libellés » s'écrit en casse normale.
- **Meta** (400, 0.6875rem) : heure et état d'envoi dans une bulle, petits compteurs. Rien de plus petit.

### Named Rules
**Règle de la graisse avant la taille.** Pour signaler du non-lu ou un élément actif, on monte d'une graisse, jamais d'un corps.

**Règle des chiffres fixes.** Heures et compteurs utilisent des chiffres à largeur fixe.

**Règle des seize pixels.** Sous le doigt, un champ de saisie fait au moins 16 px, sinon iOS zoome.

## Layout

Trois colonnes sur ordinateur : dossiers, liste, discussion. La page ne défile pas ; chaque colonne défile seule.

La mise en page suit la place disponible, en largeur et en hauteur. Trois variantes la portent dans `app/globals.css` ; `SOLO`, dans `hooks/use-media.ts`, doit rester en accord avec elles.

- **Un seul panneau (`solo`) :** moins de 768 px de large, ou moins de 1024 px de large sur moins de 480 px de haut. La liste prend tout l'écran avec quatre onglets et le bouton Écrire en bas (60 px). La discussion la remplace. Dossiers, vues et libellés s'ouvrent dans un menu qui glisse depuis la gauche ; les filtres, les vues, les réglages et l'écriture en plein écran.
- **Téléphone couché (`flat`) :** entre 576 et 1024 px de large, moins de 480 px de haut. Un seul panneau, resserré en hauteur : l'en-tête de la discussion passe de 64 à 52 px. Clavier ouvert, cet en-tête disparaît pour laisser voir le champ, et revient quand le clavier se ferme.
- **Deux panneaux (`duo`) :** à partir de 768 px de large et 480 px de haut, ou de 1024 px de large. Colonne d'icônes de 72 px, liste de 320 px, discussion. Dans la colonne étroite, un libellé s'affiche en trois lettres sur sa couleur.
- **À partir de 1024 px :** la liste passe à 360 px.
- **À partir de 1280 px :** la colonne passe à 240 px et affiche les noms.
- **À partir de 1400 px :** le panneau d'infos (320 px) se range à droite de la discussion ; avant, il s'ouvre par-dessus.

Les en-têtes font 64 px. Une ligne de discussion suit l'un des trois affichages, les mêmes que dans l'app Mac : Confort, par défaut (84 px, avatar de 48 px, puis nom, sujet et extrait sur trois lignes tronquées) ; Compact (56 px, avatar de 36 px, sujet et extrait sur la même ligne) ; Zen (44 px au doigt, 36 px à la souris, une ligne sans avatar, un point jaune pour le non-lu). Le choix se fait sur une image dans les réglages, ou dans le menu de la liste. La gouttière de liste est de 12 px. Le fil est centré dans 64rem. Deux bulles de suite du même auteur sont à 2 px, un changement d'auteur ouvre 10 px.

Les squelettes de chargement reprennent la hauteur de ligne et l'avatar de l'affichage choisi, et les largeurs des colonnes. Les photos réservent leur place en 4:3 avant d'arriver.

Les quatre bords respectent les zones sûres : `pt-safe` en haut, `pb-safe` en bas, `edge-*` sur les côtés pour l'encoche d'un téléphone couché. Les fonds vont jusqu'au bord, seul le contenu se retire. Quand le clavier s'ouvre, la hauteur de l'app suit la partie visible de l'écran (`--app-height`), et la marge du bas disparaît.

### Named Rules
**Règle du pouce.** Au doigt, une cible fait au moins 44 px. Quand le dessin est plus petit, la zone sensible déborde du dessin. À la souris, les mêmes commandes descendent à 36 ou 32 px. Un nouveau composant choisit sa taille selon le pointeur (`pointer: coarse`), comme les menus, et pas seulement selon la largeur : une tablette se touche aussi. La variante `mouse` porte cette règle : la taille du doigt est la valeur par défaut, la petite taille se demande.

**Règle de l'appui long.** L'appui long ouvre le menu d'une discussion ou d'un message. Il tolère 10 px de tremblement ; à partir de 12 px, le geste devient un glissement. Le menu tient en entier dans l'écran, et le doigt qui se lève ne choisit rien.

## Elevation & Depth

Le système est plat. La profondeur vient d'abord de la teinte (bleu de doublure sous papier blanc), puis d'un filet d'un pixel entre les colonnes et sous les en-têtes. L'ombre reste légère sous le papier posé sur la doublure, et plus franche sous ce qui flotte. En sombre, l'ombre des bulles ne se voit presque plus : c'est l'écart de teinte qui porte la séparation.

### Shadow Vocabulary
- **Papier posé** (`box-shadow: 0 1px 1px oklch(0.3 0.06 264 / 0.08), 0 2px 6px -2px oklch(0.3 0.06 264 / 0.1)`) : bulles, repères de jour et de sujet, réactions, barre d'annulation.
- **Menu** (`box-shadow: 0 4px 6px -1px rgb(0 0 0 / 0.1), 0 2px 4px -2px rgb(0 0 0 / 0.1)`) : menus, sélecteur d'emoji, bouton de retour en bas. Les menus ajoutent un contour à 10 % de l'encre.

Les fenêtres n'ont pas d'ombre : un contour à 10 % et un voile bleu nuit (`oklch(0.2 0.05 264 / 0.32)`) suffisent.

### Named Rules
**Règle du papier sur doublure.** Tout texte posé dans une discussion a son papier : bulle, pastille ou carte. Seuls les messages faits uniquement d'emojis, et leur heure, se posent à même la doublure.

## Shapes

Des coins doux dérivés d'un rayon de base de 12 px. Plus l'objet est grand, plus le coin s'ouvre : menu et bouton (12 px), dossier et pièce jointe (16.8 px), bulle (18 px), bouton Écrire du téléphone (21.6 px), carte d'accueil (26.4 px). Filtres, recherche, pastilles et boutons d'icône tactiles sont entièrement ronds.

La dernière bulle d'une suite porte une pointe : son coin bas, du côté de l'auteur, se resserre à 4.8 px. Les autres gardent quatre coins égaux.

L'avatar dit qui parle. Toujours rond (choix de Lilian, 29/12/2026) : logo pour un service, initiales pour une personne, deux pastilles superposées pour un groupe, marque-page pour mes notes. Un libellé est un petit carré de couleur aux coins de 4 px, pour ne pas ressembler à la pastille ronde de non-lu.

Les icônes sont des traits Lucide de 16 à 24 px, un peu affinés dans la navigation (1.8). L'icône active du téléphone s'épaissit à 2.2.

## Components

### Buttons
Discrets et précis : une seule action jaune par zone, le reste en contour ou sans fond.
- **Forme :** coins doux (12 px à la souris, 16.8 px au téléphone) ; icônes seules en cercle.
- **Écrire et envoyer :** fond jaune, encre bleu nuit. « Nouveau message » fait 44 px de haut dans la colonne ; au téléphone, le bouton est au milieu de la barre d'onglets (56 × 44 px), jamais posé sur la liste, où il cacherait la fin des lignes ; l'envoi est un cercle de 44 px. Sans contenu, l'envoi devient gris de champ, à pleine opacité.
- **Courant :** encre bleu nuit et texte blanc en clair, pour enregistrer ou restaurer.
- **Contour et sans fond :** Archiver, Écrire depuis les infos, Réessayer ; actions d'en-tête en icônes seules.
- **Survol et focus :** le jaune s'assombrit de 5 %, les autres prennent le gris de champ. L'appui descend le bouton d'un pixel. L'anneau de clavier n'apparaît qu'avec un pointeur fin.

### Chips
- **Filtres :** pastilles rondes de 36 px au téléphone et 32 px à l'ordinateur, sur gris de champ. L'actif suit la règle de l'état neutre. Dans une fenêtre, une pastille au repos prend un contour, car le gris de champ s'y perd. Un critère en cours porte une croix qui le retire.
- **Vue modifiée :** le titre dit « modifiée » et une pastille en contour, « Rétablir », vient en premier.
- **Non-lu :** pastille jaune de 20 px, chiffre en 700.
- **Repères de discussion :** jour en pastille ronde ; sujet d'e-mail en étiquette à coins de 12 px, avec une petite enveloppe, qui ouvre un menu.

### Filtres et vues
Un filtre réunit tous ses critères dans un panneau : plein écran au téléphone, avec un bouton qui annonce le nombre de discussions, fenêtre de 400 px à côté de la liste sur ordinateur. Une vue est un filtre gardé, avec un nom. Elle est rangée entre les dossiers et les libellés, toujours à jour, et reste sur l'appareil. Tant qu'il n'y en a pas, trois exemples s'ajoutent d'un geste. On voit combien de discussions une vue donnera avant de la créer. Dans les réglages, les filtres de Gmail s'appellent « Règles ».

### Cards / Containers
- **Coins :** fenêtres à 16.8 px, plein écran sans arrondi au téléphone pour l'écriture et les réglages.
- **Fond :** papier flottant ; blanc de page pour les états vides posés sur la doublure.
- **Ombre :** voir Elevation & Depth.
- **Pièce jointe :** ligne d'au moins 56 px, voile à 6 % de la couleur du texte, pastille d'icône de 40 px, nom, poids, téléchargement. Dans ma bulle, le voile prend donc une teinte ocre.
- **État vide :** une enveloppe ouverte dont la doublure se voit sous le rabat, un titre court, une phrase qui dit quoi faire.

### Inputs / Fields
- **Aspect :** recherche et message sans contour, sur gris de champ, très arrondis (cercle et 22 px). En sombre, leur fond est le filet de champ à 30 %. Les formulaires des réglages gardent un contour et 12 px.
- **Focus :** le champ de message montre seulement un filet ; les formulaires montrent un contour et un anneau de 3 px.
- **Erreur et désactivé :** rouge de rature, avec une phrase sous le champ ; désactivé à 50 %.

### Navigation
- **Colonne :** lignes de 40 px (44 px dans le menu du téléphone), texte clair sur encre. L'actif prend un fond bleu plus clair et la graisse 600. Seul le compteur de Discussions est jaune, car il compte du non-lu ; les autres restent pâles.
- **Menu du téléphone :** la même colonne, encre bleu nuit, 84 % de la largeur et 320 px au plus. Pli en jaune en haut, le compte en bas. Un geste vers la gauche la referme.
- **Téléphone :** quatre onglets (Menu, Discussions, Favoris, Réglages), et Écrire en jaune au milieu. L'actif a une capsule bleu de sélection, une icône épaissie et un texte en encre.
- **Réglages :** onglets sur deux rangées de trois au téléphone, tous visibles, en colonne à l'ordinateur ; l'actif est bleu de sélection.

### Ligne de discussion
Nom, sujet et extrait à gauche ; heure, libellés, étoile et non-lu à droite. La discussion ouverte est bleu de sélection. Au doigt, glisser à gauche archive, glisser à droite change le lu ; le fond change de couleur quand le geste est armé (84 px). À la souris, le bouton Archiver remplace libellés et compteur au survol. Un brouillon s'annonce en rouge dans l'extrait. Pendant une recherche, l'extrait montre le passage trouvé, avec le mot surligné en jaune, et la discussion s'ouvre sur ce message.

### Bulle de message
Mes messages à droite sur papier jaune, les autres à gauche sur papier blanc. L'heure est en bas à droite, avec une coche une fois parti et une horloge en attente. Les photos ont 4 px de marge et des coins de 16.8 px. Un vrai e-mail mis en forme garde son fond blanc et s'élargit. Les réactions chevauchent le bas de la bulle. Un message en partance entre en 200 ms par le bas et propose « Annuler l'envoi ».

### E-mail complet et historique
Dans un e-mail ouvert en entier, les messages cités restent repliés, puis se lisent comme une discussion : les miens en jaune à droite, signés « Toi », ceux des autres en blanc à gauche. Le nom de chaque auteur prend la teinte de son avatar, la même partout dans l'app. La couleur aide à suivre qui répond, mais le nom et le côté le disent aussi. Déplié, l'historique vient de lui-même dans la vue.

### Doublure d'enveloppe
Six motifs au trait : croisillons, vagues, anneaux, chevrons, tirets, écailles, sur des carreaux de 18 à 28 px. Le motif est choisi par calcul sur la clé de la discussion : une personne garde toujours le sien, mais deux personnes peuvent partager le même. Il sert de masque à un aplat d'encre à 42 %, ce qui le fait suivre le thème. Il est décoratif, ne capte aucun clic et n'est pas lu à voix haute.

### Notification
Encre de colonne, coins de 14 px, action en jaune à droite. Sur ordinateur, elle se pose au pied de la liste ; au téléphone, en haut. Elle ne couvre jamais le champ où l'on écrit.

### Site public
La page d'accueil est une conversation : le visiteur demande dans une bulle jaune, à droite, et le site répond en grand à gauche (`Exchange`, taille `answer`). Elle ne présente qu'une chose, l'app Mac, vendue à prix unique. Elle reste en clair, même quand la version web est en sombre. Textes à 1.0625rem.

Le site a sa propre palette, dans le bloc `[data-site]` de `app/globals.css` : l'encre bleu nuit y devient un anthracite neutre et la doublure un gris. Le jaune ne change pas. La version web, en pause, garde les couleurs décrites plus haut. Les fonds alternent : jaune postal pour l'ouverture et la fin, blanc pour les fonctions et le prix, gris de doublure pour l'accueil de l'app, les captures et les questions, anthracite pour les données.

Sur le site, les bulles ont quatre coins égaux : pas de pointe. Aucun titre ne finit par un point.

Le logo (`Mark`) est l'icône de l'app à plat : une enveloppe, son rabat et le point jaune qui la ferme. `app/icon.svg` en garde le relief.

- **Ouverture** : titre sur deux lignes, une phrase, un seul bouton (`Actions`), puis la fenêtre de l'app Mac en pleine largeur, filmée (`Film`, `lead`) : on ouvre une personne, on lui répond. Elle dépasse sur la section blanche, comme une lettre qui sort de son enveloppe.
- **Pli** (`Fold`) : l'échange en morceaux se replie en une seule discussion. Il s'adapte à sa boîte, pas à l'écran. Dessous, la vraie fenêtre (`Window`) et trois points courts (`Points`) : le sujet en haut, la signature repliée, les longs messages.
- **Faire le tri** (`Film`) : une scène de l'app, en pleine largeur : trois discussions passent, l'enveloppe se ferme. C'est le premier argument de la page après « Une personne, pas un fil ». Elle se joue une fois, quand elle est presque entière à l'écran, et s'arrête sur sa dernière image. Un bouton la met en pause ou la relance. Sans animation, on voit la fin. Au téléphone, un cadrage en 4:5 la remplace. La légende dit que la scène est montée, avec une boîte inventée.
- **Et tu y prends goût** : la moitié « avec plaisir » de la promesse. `Sprint` joue le compteur de deux minutes une fois, quand on le regarde, et s'arrête sur « Réglé en 1 min 12 » ; « Revoir » le relance. `Week` reprend « Ta semaine » des statistiques d’Aujourd’hui : les barres poussent une fois. Sans animation, on voit la fin. Jamais de classement entre personnes, ni de records.
- **Par où je commence** (`Film`) : les priorités d’Aujourd’hui, filmé en pleine largeur : on répond sur place, la suivante s'ouvre. Dessous, trois points : à répondre, à relancer, les statistiques.
- **À faire** (`Window`, `NewTask`, `ForMyAI`) : la liste de l'app, puis la vraie carte d'une nouvelle tâche, avec le titre qui s'écrit tout seul et l'e-mail qui revient. « Copier pour mon IA » copie vraiment un exemple, avec les mots de l'app : le visiteur l'essaie dans la sienne.
- **Contacts et fichiers** (`Film`) : on choisit une personne, ses sujets s'affichent, puis ses pièces jointes. La scène tient à côté du texte, pas en pleine largeur.
- **Fonctions** (`Gestures`) : chaque geste est montré avec les pièces de Pli (annuler, chercher, filtrer), jamais avec une icône seule. Les fonds varient.
- **Apparence** (`Taste`) : thème, liste et lumière se choisissent, et la vraie capture correspondante s'affiche. Départ en Sapin, Compact, clair.
- **Captures** : toujours l'app Mac avec la boîte de démonstration, jamais le navigateur. Le texte alternatif le dit. Au téléphone, on recadre sur la partie utile au lieu de réduire toute la fenêtre. Une carte de l'app se montre détourée, sans la fenêtre autour (`Card`), et garde son arrondi à toutes les tailles. Les captures sont en sombre, sauf dans « Apparence ». Films et photos montrent Pli 2 pour Mac (version 226) : à chaque changement visible de l'app, on les refait ensemble, avec les mêmes personnes.
- **Questions courtes** (`Answers`) : tout est lisible sans clic, bulle jaune puis bulle blanche.
- **Prix** (`Offer`) : une seule carte anthracite, le montant en très grand, ce qui est compris, puis à côté ce qui se passe après un an. Tous les chiffres viennent de `lib/offer.ts`.
- **Pas encore en vente** : écrit en toutes lettres, sous le bouton du haut et dans la carte du prix. Jamais un bouton grisé ni une fausse date.
- **Fin de page** (`Closing`) : l'offre en une phrase sur le jaune, et le même bouton qu'en haut.
- **Choix** (`Choices`) : le même groupe de boutons pour le pli et l'apparence, 44 px de haut au moins.

### Mouvement
Des mouvements courts qui expliquent un déplacement : 100 ms pour menus et fenêtres, 150 à 200 ms pour les apparitions, 220 ms avec `cubic-bezier(0.22, 1, 0.36, 1)` pour le retour d'un glissement. La discussion entre par la droite au téléphone. Avec « réduire les animations », tout devient immédiat.

## Do's and Don'ts

### Do:
- Poser une doublure derrière toute nouvelle vue de discussion et donner un papier à chaque texte posé dessus.
- Réserver `signal` au non-lu, à l'écriture et à l'envoi, avec l'encre bleu nuit par-dessus.
- Marquer un état actif par un fond neutre et une graisse de plus.
- Vérifier chaque écran en sombre, surtout s'il utilise `primary`.
- Garder 44 px sous le doigt et 16 px dans les champs.
- Passer par les jetons existants et les composants de base avant d'écrire une couleur ou une forme.
- Donner aux squelettes la taille exacte du contenu attendu.

### Don't:
- **Ne pas** colorer en jaune un dossier, un onglet, un filtre ou une décoration.
- **Ne pas** utiliser l'ambre des favoris comme second jaune.
- **Ne pas** écrire en blanc sur le jaune postal.
- **Ne pas** changer la forme d'avatar pour le style : elle dit le type de correspondant.
- **Ne pas** montrer un anneau de focus au toucher sur un bouton, un lien ou un onglet.
- **Ne pas** ajouter une ombre à une colonne, un en-tête ou une ligne de liste.
