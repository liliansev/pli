/**
 * L'offre de l'app Mac. Tout ce que le site dit du prix vient d'ici : changer une ligne suffit.
 * Le prix de 39 € avec un an de mises à jour est choisi depuis le 26 décembre 2026.
 * Le reste (reprise, corrections, nombre de Mac, remboursement) est validé depuis le 29 décembre 2026.
 */
export const OFFER = {
  /** Prix en euros, toutes taxes comprises, payé une seule fois. */
  price: 39,
  /** Reprendre un an de nouveautés, seulement si on le veut. */
  renewal: 19,
  /** Années de nouveautés comprises dans le prix. */
  news: 1,
  /** Années de corrections gratuites après l'achat : sécurité, ou changement chez Google. */
  fixes: 2,
  /** Nombre de Mac pour une licence. */
  macs: 2,
  /** Jours pour être remboursé. */
  refund: 30,
}

/**
 * Page de paiement. Vide tant que la vente n'est pas ouverte.
 * C'est le seul endroit à remplir : le site passe alors de lui-même à « Acheter Pli ».
 */
export const BUY_URL: string = ""

const euros = (amount: number) => new Intl.NumberFormat("fr-FR", { style: "currency", currency: "EUR", minimumFractionDigits: Number.isInteger(amount) ? 0 : 2 }).format(amount)
const years = (count: number) => (count === 1 ? "un an" : `${["zéro", "un", "deux", "trois", "quatre", "cinq"][count] ?? count} ans`)

export const PRICE = euros(OFFER.price)
export const RENEWAL = euros(OFFER.renewal)
export const NEWS = years(OFFER.news)
export const FIXES = years(OFFER.fixes)
export const MACS = `${OFFER.macs}\u00a0Mac`
export const REFUND = `${OFFER.refund}\u00a0jours`
