import { CONTACT_LABEL, CONTACT_URL, REPO_URL } from "@/lib/site"

export type Offer = {
  id: "libre" | "heberge" | "equipe"
  name: string
  price: string
  unit: string
  /** Autre façon de payer, ou précision sur le prix. */
  note: string
  pitch: string
  points: string[]
  /** Dit pourquoi l'offre n'est pas encore achetable. */
  status?: string
  action: { label: string; href: string }
}

/** Source unique des tarifs : la page d'accueil et les conditions lisent cette liste. */
export const OFFERS: Offer[] = [
  {
    id: "libre",
    name: "Libre",
    price: "0 €",
    unit: "pour toujours",
    note: "Licence AGPL-3.0",
    pitch: "Tu installes Pli sur ta machine ou ton serveur, avec ta propre clé Google.",
    points: ["Toutes les fonctions, sans limite", "Le guide d'installation, étape par étape", "Le code à lire, modifier et partager"],
    action: { label: "Voir le code", href: REPO_URL },
  },
  {
    id: "heberge",
    name: "Hébergé",
    price: "6 €",
    unit: "par mois",
    note: "Ou 60 € par an, par boîte Gmail",
    pitch: "Tu connectes ta boîte et c'est tout. Le serveur et les mises à jour sont pour nous.",
    points: ["Exactement les mêmes fonctions que Libre", "Rien à installer, sur ordinateur et téléphone", "Tu arrêtes quand tu veux, tes messages restent dans Gmail"],
    status: "Pas encore ouvert : Google doit d'abord valider l'application.",
    action: { label: "Suivre l'ouverture", href: `${REPO_URL}/issues/1` },
  },
  {
    id: "equipe",
    name: "Équipe",
    price: "490 €",
    unit: "une seule fois",
    note: "Hors taxes, quel que soit le nombre de boîtes",
    pitch: "On installe Pli sur le serveur de ton entreprise, réservé à ton domaine Google Workspace.",
    points: ["Installation et réglage du projet Google", "Aucune validation Google à attendre", "Tes e-mails ne passent que par ton serveur et Google"],
    action: { label: CONTACT_LABEL, href: CONTACT_URL },
  },
]
