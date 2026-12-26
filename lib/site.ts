export const SITE_NAME = "Pli"
export const SITE_DESCRIPTION = "Une app Mac qui présente Gmail comme une messagerie."
export const REPO_URL = process.env.NEXT_PUBLIC_REPO_URL?.trim() || "https://github.com/liliansev/pli"
/** Code de l'app Mac. À passer sur `tree/main/mac` quand la branche sera fusionnée. */
export const MAC_CODE_URL = `${REPO_URL}/tree/claude/mac/mac`
/**
 * Ce que l'app Mac apprend à faire en ce moment. L'accueil n'en dit rien tant que c'est `false`.
 * Passer à `true` seulement quand `mac/README.md` le décrit.
 */
export const MAC_READY: Record<"triage" | "todo" | "freshStart" | "appleReminders", boolean> = { triage: false, todo: false, freshStart: false, appleReminders: false }
/** Adresse de contact affichée sur le site. Sans elle, on renvoie vers les demandes GitHub. */
const CONTACT_EMAIL = process.env.NEXT_PUBLIC_CONTACT_EMAIL?.trim()
export const CONTACT_URL = CONTACT_EMAIL ? `mailto:${CONTACT_EMAIL}` : `${REPO_URL}/issues/new`
export const CONTACT_LABEL = CONTACT_EMAIL ? "Nous écrire" : "Demander sur GitHub"
/** Personne ou société qui propose cette installation, affichée dans les conditions et le pied de page. */
export const PUBLISHER = process.env.NEXT_PUBLIC_PUBLISHER?.trim()
export const APP_PATH = "/app"
