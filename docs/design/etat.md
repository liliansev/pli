# État du design : Pli pour iPhone

Phase : MVP, utilisable au quotidien, pas publié
Plateforme : iOS 26 et plus, SwiftUI, dossier `ios/`, moteur `PliKit` partagé avec le Mac
Dernière revue : 28/12/2026, trois relectures de code (29 points) corrigées, parcours principaux joués dans le simulateur avec la boîte de démonstration. Pas de revue exhaustive de tous les écrans.

## Corrections ouvertes

- Pastille des non-lus un peu ovale en très grand texte.
- « Re: » encore affiché dans l'objet des brouillons.
- Une discussion dont un envoi a échoué n'est pas marquée dans la liste.

## Pas vérifié

- Réveil en arrière-plan décidé par l'iPhone, et envoi repris à ce moment-là : impossible dans le simulateur.
- Photo encore dans iCloud, retour haptique, défilement réel : sur le téléphone seulement.
- Annulation de la page de connexion Google.
- Dossiers déplacés à la voix (« Monter », « Descendre » de VoiceOver), et un libellé refusé par Gmail en le déplaçant.

- « Repartir à neuf » jusqu'au bout sur l'iPhone : la démo n'a pas de courrier assez vieux. Le compte et le cas vide sont vérifiés, le geste lui-même est couvert par les essais de `PliKit`.
- Règles, signature, réponse d'absence et libellés enregistrés dans un vrai Gmail depuis l'iPhone : essayés sur la démo seulement.
- Tâches partagées par iCloud entre un vrai Mac et un vrai iPhone : essayé avec deux boîtes simulées, et avec Rappels sur un seul appareil.
- Une vraie invitation reçue de Google Agenda ou d'Outlook : les essais lisent des exemples de leur format.

## Décisions prises

- 28/12/2026 : les tâches passent par la liste « Pli » de Rappels (accord de Lilian). Les rendez-vous vont dans Calendrier, jamais les tâches : Calendrier montre déjà les rappels datés.

- 28/12/2026 : l'iPhone reprend les fonctions du Mac (graphiques d'Accueil, filtres et vues, sélection multiple, ménage, fiche d'une personne, libellés, règles, signature, absence, 2 minutes). Restent propres au Mac : raccourcis clavier, mode Zen, répondre depuis l'Accueil.
- 28/12/2026 : repris de Gmail à la demande de Lilian : lignes aérées, libellé et trombone sur la ligne, dossiers avec icônes et compteurs, réglages en rubriques colorées. Pas repris : la barre de recherche en haut, la recherche reste sous le pouce.

## Décisions en attente

Aucune.

Prochaine étape : avis de Lilian après usage sur son iPhone, puis essai du partage des tâches entre les deux vrais appareils.

## Reprise technique

- `ios/scripts/build.sh` compile pour le simulateur, `build.sh device` pour un iPhone.
- Options Debug : `-demo YES`, `-lectureSeule YES`, `-onglet`, `-dossier`, `-ouvre`, `-tri YES`, `-reglages YES`, `-dossiers YES`, `-releve 6`, `-rappels YES`, `-coupe YES`, `-base nom`, `-invitation YES` (les fichiers de la démo deviennent une invitation), `-panneau filtres|menage|neuf|infos`, `-vraisRappels YES` (la démo dans l'app Rappels du simulateur), `-refuse YES`.
- Un sélecteur système (photos, fichiers) retire le clavier : la vue qui le présente ne doit pas dépendre du focus.
- Une question posée par `app.ask` s'affiche dans la feuille du dessus : toute nouvelle feuille porte `Asks`.
- Un menu d'appui long se met dans une vue à part, pas dans une méthode `@ViewBuilder`.
- Un geste UIKit posé sur une liste de boutons (`UIGestureRecognizerRepresentable`) n'est reconnu que si son délégué accepte les autres gestes ; il refuse les défilements, sinon le panneau bouge avec la ligne.
- Un repère de coordonnées nommé ne traverse pas `NavigationStack` : mesurer dans `.global`.
- L'aperçu de lien de `WKWebView` ouvre la page chez l'expéditeur : toujours fournir sa propre configuration de menu. L'enregistrement d'une image demande `NSPhotoLibraryAddUsageDescription`.
- Un e-mail mis en page attend le lancement de son moteur : `MailPages.warm()` en garde deux prêts.
- Partage des tâches : l'adresse `pli://tache/…` écrite sous chaque rappel porte tout ce qu'il faut à l'autre appareil (`TodoTrail`). Une tâche supprimée dans Pli y laisse un mot, effacé par l'autre appareil ; supprimée dans Rappels, elle reste dans Pli.
- Une sélection garde les discussions telles qu'on les a vues (`AppModel.picked`) : un sujet arrivé depuis ne part pas avec elles.
- Une feuille cache l'avis du bas de l'écran : toute nouvelle feuille porte `NoticeBar`.
- `EKEventEditViewController` ajoute un rendez-vous sans demander l'accès au calendrier.
