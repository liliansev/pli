import { CONTACT_LABEL, CONTACT_URL, REPO_URL } from "@/lib/site"

/** Les lignes du tableau de comparaison, dans l'ordre d'affichage. */
export const CRITERIA = ["Pour qui", "Disponible", "Qui installe", "Trajet des e-mails", "Clé Google", "Boîtes Gmail", "Mises à jour"] as const

export type Offer = {
  id: "libre" | "heberge" | "equipe"
  name: string
  price: string
  unit: string
  /** Autre façon de payer, ou précision sur le prix. */
  note: string
  pitch: string
  points: string[]
  details: Record<(typeof CRITERIA)[number], string>
  /** Offre pas encore achetable, et pourquoi. */
  closed?: { label: string; reason: string }
  action: { label: string; href: string }
}

export const OFFERS_SUMMARY = "Les trois offres ouvrent exactement le même Pli. Ce qui change : qui l'installe, et où il tourne."

/** Prix de l'offre Hébergé, en euros et par compte Gmail connecté. L'année revient au prix de dix mois. */
export const HOSTED = { month: 9, year: 90 }

export const euros = (value: number) => `${value.toLocaleString("fr-FR", { minimumFractionDigits: value % 1 ? 2 : 0 })}\u00a0€`

/** Source unique des tarifs : l'accueil, la page Tarifs et les conditions lisent cette liste. */
export const OFFERS: Offer[] = [
  {
    id: "libre",
    name: "Libre",
    price: euros(0),
    unit: "pour toujours",
    note: "Licence AGPL-3.0",
    pitch: "Tu installes Pli sur ta machine ou ton serveur, avec ta propre clé Google.",
    points: ["Toutes les fonctions, sans limite", "Le guide d'installation, étape par étape", "Le code à lire, modifier et partager"],
    details: {
      "Pour qui": "Toi, si ouvrir un terminal ne te fait pas peur",
      "Disponible": "Maintenant",
      "Qui installe": "Toi, en suivant le guide",
      "Trajet des e-mails": "Gmail, puis ta machine ou ton serveur",
      "Clé Google": "La tienne, gratuite à créer",
      "Boîtes Gmail": "Pas de limite de notre part",
      "Mises à jour": "Gratuites, à installer toi-même",
    },
    action: { label: "Installer Pli", href: `${REPO_URL}#readme` },
  },
  {
    id: "heberge",
    name: "Hébergé",
    price: euros(HOSTED.month),
    unit: "par mois et par compte",
    note: `Ou ${euros(HOSTED.year)} par an et par compte`,
    pitch: "Tu connectes ta boîte et c'est tout. Le serveur et les mises à jour sont pour nous.",
    points: ["Toutes les fonctions, sur ordinateur et téléphone", "Rien à installer, mises à jour comprises", "Tu arrêtes quand tu veux, tes messages restent dans Gmail"],
    details: {
      "Pour qui": "Toi, si tu veux juste ouvrir ta boîte",
      "Disponible": "Pas encore",
      "Qui installe": "Personne, rien à installer",
      "Trajet des e-mails": "Gmail, puis notre serveur, qui n'enregistre pas tes messages",
      "Clé Google": "La nôtre",
      "Boîtes Gmail": `Autant que tu veux, ${euros(HOSTED.month)} chacune`,
      "Mises à jour": "Comprises, tu n'as rien à faire",
    },
    closed: { label: "Pas encore ouvert", reason: "Google doit d'abord valider l'application." },
    action: { label: "Suivre l'ouverture", href: `${REPO_URL}/issues/1` },
  },
  {
    id: "equipe",
    name: "Équipe",
    price: euros(490),
    unit: "une seule fois",
    note: "Hors taxes, quel que soit le nombre de boîtes",
    pitch: "On installe Pli sur le serveur de ton entreprise, réservé à ton domaine Google Workspace.",
    points: ["Installation et réglage du projet Google", "Un an de mises à jour inclus", "Aucune validation Google à attendre", "Tes e-mails ne passent que par ton serveur et Google"],
    details: {
      "Pour qui": "Une entreprise sous Google Workspace",
      "Disponible": "Sur demande",
      "Qui installe": "Nous, sur ton serveur",
      "Trajet des e-mails": "Gmail, puis le serveur de ton entreprise",
      "Clé Google": "Celle de ton entreprise, on la règle avec toi",
      "Boîtes Gmail": "Toutes celles de ton domaine",
      "Mises à jour": "Un an inclus, on les installe",
    },
    action: { label: CONTACT_LABEL, href: CONTACT_URL },
  },
]
