import { betterAuth } from "better-auth"
import { nextCookies } from "better-auth/next-js"
import { env } from "@/lib/env"

/** Accès complet à la boîte (suppression définitive comprise) + réglages (signature, absence, filtres). */
export const GMAIL_SCOPES = [
  "https://mail.google.com/",
  "https://www.googleapis.com/auth/gmail.settings.basic",
]

const WEEK = 60 * 60 * 24 * 7

/** Sans base de données : session et jetons Google vivent dans des cookies chiffrés et httpOnly. */
export const auth = betterAuth({
  baseURL: env.BETTER_AUTH_URL ?? "http://localhost:3000",
  // Le secret de repli ne sert qu'à charger le module en mode démo : la connexion Google exige le vrai.
  secret: env.BETTER_AUTH_SECRET ?? "demo-seulement-aucune-session-reelle-ici",
  session: {
    expiresIn: WEEK * 8,
    cookieCache: { enabled: true, maxAge: WEEK * 8, strategy: "jwe", refreshCache: true },
  },
  account: { storeStateStrategy: "cookie", storeAccountCookie: true },
  socialProviders: {
    google: {
      clientId: env.GOOGLE_CLIENT_ID ?? "",
      clientSecret: env.GOOGLE_CLIENT_SECRET ?? "",
      accessType: "offline",
      prompt: "select_account consent",
      scope: GMAIL_SCOPES,
    },
  },
  plugins: [nextCookies()],
})
