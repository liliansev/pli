# État du design : Pli pour iPhone

Phase : MVP, utilisable au quotidien, pas publié
Plateforme : iOS 26 et plus, SwiftUI, dossier `ios/`, moteur `PliKit` partagé avec le Mac
Dernière revue : 28/12/2026, deux relectures de code (20 points) corrigées, parcours principaux joués dans le simulateur avec la boîte de démonstration. Pas de revue exhaustive de tous les écrans.

## Corrections ouvertes

- Pastille des non-lus un peu ovale en très grand texte.
- « Re: » encore affiché dans l'objet des brouillons.
- Une discussion dont un envoi a échoué n'est pas marquée dans la liste.

## Pas vérifié

- Réveil en arrière-plan décidé par l'iPhone, et envoi repris à ce moment-là : impossible dans le simulateur.
- Photo encore dans iCloud, retour haptique, défilement réel : sur le téléphone seulement.
- Annulation de la page de connexion Google.
- Dossiers déplacés à la voix (« Monter », « Descendre » de VoiceOver), et un libellé refusé par Gmail en le déplaçant.

- Tâches partagées par iCloud entre un vrai Mac et un vrai iPhone : essayé avec deux boîtes simulées, et avec Rappels sur un seul appareil.
- Une vraie invitation reçue de Google Agenda ou d'Outlook : les essais lisent des exemples de leur format.

## Décisions prises

- 28/12/2026 : les tâches passent par la liste « Pli » de Rappels (accord de Lilian). Les rendez-vous vont dans Calendrier, jamais les tâches : Calendrier montre déjà les rappels datés.

## Décisions en attente

Aucune.

Prochaine étape : version Mac qui lit et écrit la nouvelle note des rappels, puis essai du partage entre les deux vrais appareils.

## Reprise technique

- `ios/scripts/build.sh` compile pour le simulateur, `build.sh device` pour un iPhone.
- Options Debug : `-demo YES`, `-lectureSeule YES`, `-onglet`, `-dossier`, `-ouvre`, `-tri YES`, `-reglages YES`, `-dossiers YES`, `-releve 6`, `-rappels YES`, `-coupe YES`, `-base nom`, `-invitation YES` (les fichiers de la démo deviennent une invitation), `-vraisRappels YES` (la démo dans l'app Rappels du simulateur), `-refuse YES`.
- Un sélecteur système (photos, fichiers) retire le clavier : la vue qui le présente ne doit pas dépendre du focus.
- Une question posée par `app.ask` s'affiche dans la feuille du dessus : toute nouvelle feuille porte `Asks`.
- Un menu d'appui long se met dans une vue à part, pas dans une méthode `@ViewBuilder`.
- Un geste UIKit posé sur une liste de boutons (`UIGestureRecognizerRepresentable`) n'est reconnu que si son délégué accepte les autres gestes ; il refuse les défilements, sinon le panneau bouge avec la ligne.
- Un repère de coordonnées nommé ne traverse pas `NavigationStack` : mesurer dans `.global`.
- L'aperçu de lien de `WKWebView` ouvre la page chez l'expéditeur : toujours fournir sa propre configuration de menu. L'enregistrement d'une image demande `NSPhotoLibraryAddUsageDescription`.
- Un e-mail mis en page attend le lancement de son moteur : `MailPages.warm()` en garde deux prêts.
- Partage des tâches : l'adresse `pli://tache/…` écrite sous chaque rappel porte tout ce qu'il faut à l'autre appareil (`TodoTrail`). Une tâche supprimée dans Pli y laisse un mot, effacé par l'autre appareil ; supprimée dans Rappels, elle reste dans Pli.
- `EKEventEditViewController` ajoute un rendez-vous sans demander l'accès au calendrier.
