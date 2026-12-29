# Version web de Pli : la connecter à Gmail

> **Cette version est en pause.** Pli est maintenant une [app Mac](../README.md). Le code de la version web reste public, mais il n'avance plus et rien n'est prévu pour l'instant. Ce guide reste là pour qui voudrait l'étudier.

La version web tourne chez toi, avec ta propre clé Google. Compte une dizaine de minutes la première fois.

Commence par [lancer le site](../README.md#ce-dépôt).

## 1. Créer un projet Google

1. Ouvre la [console Google Cloud](https://console.cloud.google.com/projectcreate) avec le compte de ton choix.
2. Donne un nom au projet, par exemple « Pli », puis clique sur **Créer**.
3. Vérifie que ce projet est bien sélectionné en haut de la page. Toutes les étapes suivantes s'y passent.

## 2. Activer l'API Gmail

Ouvre la page de l'[API Gmail](https://console.cloud.google.com/apis/library/gmail.googleapis.com) et clique sur **Activer**.

## 3. Régler l'écran d'autorisation

Ouvre [Google Auth Platform](https://console.cloud.google.com/auth/overview) et clique sur **Commencer**.

1. **Informations sur l'application** : mets « Pli » comme nom, et ton adresse comme adresse d'assistance.
2. **Cible** : choisis **Externe** pour une adresse en `@gmail.com`. Si ton adresse dépend de Google Workspace, choisis **Interne** : tu évites les limites décrites plus bas.
3. **Coordonnées** : remets ton adresse, puis valide.
4. Avec une cible externe, ouvre [Audience](https://console.cloud.google.com/auth/audience) et ajoute ton adresse Gmail dans **Utilisateurs test**. Sans ça, Google refusera ta connexion.

## 4. Créer la clé

Ouvre [Clients](https://console.cloud.google.com/auth/clients) et clique sur **Créer un client**.

1. Type d'application : **Application Web**.
2. Dans **URI de redirection autorisés**, ajoute exactement :

   ```
   http://localhost:3000/api/auth/callback/google
   ```

3. Clique sur **Créer** et garde la fenêtre ouverte : l'ID client et le code secret servent à l'étape suivante.

## 5. Donner la clé à Pli

Dans le dossier de Pli :

```bash
cp .env.example .env.local
node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
```

Ouvre `.env.local` et remplis :

- `GOOGLE_CLIENT_ID` : l'ID client ;
- `GOOGLE_CLIENT_SECRET` : le code secret du client ;
- `BETTER_AUTH_SECRET` : la ligne affichée par la seconde commande.

Ce fichier contient tes secrets. Git l'ignore déjà : ne le partage pas.

## 6. Se connecter

Dans le terminal, arrête Pli avec `Ctrl + C`, puis relance `pnpm dev`. Ouvre http://localhost:3000/app et clique sur **Connecter Gmail**.

Pli doit tourner sur le port 3000, celui déclaré chez Google. Si le terminal annonce un autre port, ferme le programme qui occupe déjà le 3000.

Google affiche un avertissement, « Google n'a pas validé cette application ». C'est attendu : l'application est la tienne. Clique sur **Continuer**, puis coche toutes les autorisations demandées.

## Installer sur un serveur

Pli a besoin de Node.js 20 ou plus récent et d'une adresse en `https`. Il n'y a pas de base de données à prévoir.

1. Ajoute `https://ton-domaine.fr/api/auth/callback/google` aux URI de redirection de ton client Google.
2. Sur le serveur, définis les mêmes variables que plus haut, avec `BETTER_AUTH_URL=https://ton-domaine.fr`.
3. Construis puis lance Pli :

   ```bash
   pnpm install
   pnpm build
   pnpm start
   ```

Seules les adresses que tu as ajoutées comme utilisateurs test, ou les membres de ton entreprise avec une cible interne, peuvent se connecter.

Quatre variables facultatives changent les liens et les mentions du site. Elles sont lues au moment du `pnpm build` :

- `NEXT_PUBLIC_REPO_URL` : l'adresse de ton dépôt, si tu publies une version modifiée ;
- `NEXT_PUBLIC_CONTACT_EMAIL` : l'adresse de contact à afficher. Sans elle, les liens de contact mènent aux tickets GitHub ;
- `NEXT_PUBLIC_PUBLISHER` : ton nom ou celui de ta société, affiché dans les mentions légales et en bas de page ;
- `NEXT_PUBLIC_HOST` : le nom et l'adresse de ton hébergeur, affichés dans les mentions légales.

## En cas de problème

**Il faut se reconnecter tous les 7 jours.** C'est la règle de Google pour une application externe en mode test. Une cible interne n'a pas cette limite.

**« Erreur 403 : access_denied ».** Ton adresse n'est pas dans les utilisateurs test (étape 3).

**« Erreur 400 : redirect_uri_mismatch ».** L'URI de l'étape 4 ne correspond pas à l'adresse que tu utilises. Vérifie `http` ou `https`, le port, et l'absence de barre oblique à la fin.

**Le bouton « Connecter Gmail » n'apparaît pas.** Il manque une des trois clés dans `.env.local`, ou Pli n'a pas été relancé depuis.

**« Gmail demande une petite pause ».** Google limite le nombre de lectures par minute. Pli attend et reprend tout seul.
