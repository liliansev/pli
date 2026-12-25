export const SITE_NAME = "Pli"
export const SITE_DESCRIPTION = "Une app Mac gratuite qui présente Gmail comme une messagerie."
export const REPO_URL = process.env.NEXT_PUBLIC_REPO_URL?.trim() || "https://github.com/liliansev/pli"
/**
 * Adresse de l'app à télécharger. Vide tant qu'aucune version signée n'existe.
 * C'est le seul endroit à remplir : le site passe alors de lui-même à « Télécharger pour Mac ».
 */
export const MAC_DOWNLOAD_URL: string = ""
/** Code de l'app Mac. À passer sur `tree/main/mac` quand la branche sera fusionnée. */
export const MAC_CODE_URL = `${REPO_URL}/tree/claude/mac/mac`
/** Adresse de contact affichée sur le site. Sans elle, on renvoie vers les demandes GitHub. */
const CONTACT_EMAIL = process.env.NEXT_PUBLIC_CONTACT_EMAIL?.trim()
export const CONTACT_URL = CONTACT_EMAIL ? `mailto:${CONTACT_EMAIL}` : `${REPO_URL}/issues/new`
export const CONTACT_LABEL = CONTACT_EMAIL ? "Nous écrire" : "Demander sur GitHub"
/** Personne ou société qui propose cette installation, affichée dans les conditions et le pied de page. */
export const PUBLISHER = process.env.NEXT_PUBLIC_PUBLISHER?.trim()
export const APP_PATH = "/app"
