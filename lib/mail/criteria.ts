import type { Label, ThreadSummary } from "@/lib/gmail/types"
import { isSystemView, SYSTEM_VIEWS, viewQuery, viewTitle, type Conversation } from "@/lib/mail/conversations"
import type { Criteria, SavedView } from "@/lib/validations/views"

export const KINDS = { people: "Personnes", group: "Groupes", channel: "Canaux" } as const satisfies Record<NonNullable<Criteria["kind"]>, string>
export const TURNS = { answer: "À répondre", waiting: "En attente de réponse" } as const satisfies Record<NonNullable<Criteria["turn"]>, string>
export const PERIODS = {
  "1d": { title: "24 heures", q: "newer_than:1d" },
  "7d": { title: "7 jours", q: "newer_than:7d" },
  "30d": { title: "30 jours", q: "newer_than:30d" },
  "3m": { title: "3 mois", q: "newer_than:3m" },
  old1m: { title: "Plus d'un mois", q: "older_than:1m" },
  old1y: { title: "Plus d'un an", q: "older_than:1y" },
} as const satisfies Record<NonNullable<Criteria["period"]>, { title: string; q: string }>

/** Où une vue peut chercher. Un libellé s'ajoute à la liste quand la vue en vient. */
export const SCOPES = ["INBOX", "ALL", "ARCHIVE", "SENT"] as const
export const scopeTitle = (scope: string, labels: Label[]) =>
  scope === "ALL" ? "Toute la boîte" : isSystemView(scope) || labels.some((l) => l.id === scope) ? viewTitle(scope, labels) : "Libellé supprimé"

/** Des vues utiles à presque tout le monde, à ajouter d'un geste. */
export const STARTERS: Omit<SavedView, "id">[] = [
  { name: "À répondre", scope: "INBOX", criteria: { kind: "people", turn: "answer", period: "30d" } },
  { name: "En attente de réponse", scope: "ALL", criteria: { kind: "people", turn: "waiting", period: "30d" } },
  { name: "Avec pièce jointe", scope: "ALL", criteria: { files: true, period: "3m" } },
]

/* --- Lire un filtre --- */

/** Un critère vidé disparaît : deux filtres égaux s'écrivent toujours pareil. */
export function tidy(criteria: Criteria): Criteria {
  const text = (value?: string) => value?.trim() || undefined
  const { kind, turn, unread, starred, files, period } = criteria
  const labels = criteria.labels?.length ? criteria.labels.toSorted() : undefined
  const all = { kind, turn, unread, starred, files, labels, period, who: text(criteria.who), words: text(criteria.words), without: text(criteria.without) }
  return Object.fromEntries(Object.entries(all).filter(([, value]) => value !== undefined)) as Criteria
}
export const sameCriteria = (a: Criteria, b: Criteria) => JSON.stringify(tidy(a)) === JSON.stringify(tidy(b))
export const isEmpty = (criteria: Criteria) => Object.keys(tidy(criteria)).length === 0

export type Part = { id: string; text: string; without: Criteria }

/** Chaque critère en clair, avec le filtre qui reste quand on le retire. */
export function readCriteria(input: Criteria, labels: Label[]): Part[] {
  const c = tidy(input)
  const drop = (key: keyof Criteria): Criteria => ({ ...c, [key]: undefined })
  const parts: (Part | false | undefined | "")[] = [
    c.unread && { id: "unread", text: "Non lus", without: drop("unread") },
    c.turn && { id: "turn", text: TURNS[c.turn], without: drop("turn") },
    c.starred && { id: "starred", text: "Favoris", without: drop("starred") },
    c.files && { id: "files", text: "Pièce jointe", without: drop("files") },
    c.kind && { id: "kind", text: KINDS[c.kind], without: drop("kind") },
    c.who && { id: "who", text: `Avec ${c.who}`, without: drop("who") },
    ...(c.labels ?? []).map((id) => ({
      id: `label-${id}`,
      text: labels.find((l) => l.id === id)?.name ?? "Libellé supprimé",
      without: { ...c, labels: c.labels?.filter((l) => l !== id) },
    })),
    c.period && { id: "period", text: PERIODS[c.period].title, without: drop("period") },
    c.words && { id: "words", text: `« ${c.words} »`, without: drop("words") },
    c.without && { id: "without", text: `Sans « ${c.without} »`, without: drop("without") },
  ]
  return parts.filter((part): part is Part => Boolean(part))
}

/* --- L'appliquer : Gmail cherche, puis on affine ce que lui seul ne sait pas dire --- */

/** Un libellé supprimé ne doit rien trouver, plutôt que de laisser passer toute la boîte. */
const NOTHING = "label:pli-libelle-supprime"

/** Dans une recherche, Gmail écrit les libellés en minuscules et avec des tirets. */
export const labelTerm = (name: string) => `label:${name.toLowerCase().replace(/[\s/&|(){}"]/g, "-")}`

const quote = (text: string) => {
  const clean = text.replace(/["{}()]/g, " ").trim()
  return /\s/.test(clean) ? `"${clean}"` : clean
}
const anyOf = (terms: string[]) => (terms.length > 1 ? `{${terms.join(" ")}}` : (terms[0] ?? ""))

const PLACES: Record<string, string> = { INBOX: "in:inbox", SENT: "in:sent", ARCHIVE: SYSTEM_VIEWS.ARCHIVE.q, ALL: "" }

/** Ce qu'il faut demander à Gmail, ou rien quand le dossier déjà chargé suffit. */
export function criteriaRequest(scope: string, input: Criteria, labels: Label[]): { label?: string; q?: string } | null {
  const c = tidy(input)
  const people = (c.who ?? "").split(/[,;]/).map(quote).filter(Boolean)
  const asked = [
    c.unread && "is:unread",
    c.starred && "is:starred",
    c.files && "has:attachment",
    c.turn === "waiting" && "from:me",
    people.length > 0 && `{${people.flatMap((p) => [`from:${p}`, `to:${p}`]).join(" ")}}`,
    c.period && PERIODS[c.period].q,
    c.words,
    ...(c.without?.match(/"[^"]+"|\S+/g) ?? []).map((word) => `-${word.replace(/^-+/, "")}`).filter((word) => word.length > 1),
  ].filter(Boolean)
  if (!asked.length && !c.labels?.length) return null

  const nameOf = (id: string) => labels.find((l) => l.id === id)?.name
  const known = (c.labels ?? []).filter(nameOf)
  const lost = Boolean(c.labels?.length) && !known.length
  // Un seul libellé se demande par son identifiant : aucun risque d'erreur sur son nom.
  if (known.length === 1 && scope in PLACES) return { label: known[0], q: [PLACES[scope], ...asked].filter(Boolean).join(" ") || undefined }
  const term = lost ? NOTHING : anyOf(known.map((id) => labelTerm(nameOf(id) ?? "")))
  const base = viewQuery(scope)
  return { label: base.label, q: [base.q, ...asked, term].filter(Boolean).join(" ") }
}

/** Tant que Gmail n'a pas répondu, le dossier déjà chargé donne une première réponse, sauf sur ce qu'il ne contient pas. */
export const canPreview = ({ files, period, who, words, without }: Criteria) => !files && !period && !who && !words && !without
/** Ces critères ne se demandent pas à Gmail : il faut lire les discussions pour savoir. */
export const needsReading = ({ kind, turn }: Criteria) => Boolean(kind || turn)

/** Un emoji posé sur un message clôt l'échange : personne n'attend plus rien. Gmail l'envoie comme un message, dans la langue de son auteur. */
const REACTION = /^.{1,60}? (a réagi|reacted) /

function lastWriter(threads: ThreadSummary[]) {
  let last: ThreadSummary["messages"][number] | undefined
  for (const message of threads.flatMap((t) => t.messages)) {
    if (["DRAFT", "TRASH", "SPAM"].some((l) => message.labelIds.includes(l))) continue
    if (!last || message.date > last.date) last = message
  }
  return last && !REACTION.test(last.snippet) ? last.from.email : undefined
}

export function fits(conversation: Conversation, c: Criteria, mine: Set<string>) {
  const { kind, labelIds, threads } = conversation
  if (c.unread && !labelIds.includes("UNREAD")) return false
  if (c.starred && !labelIds.includes("STARRED")) return false
  if (c.labels?.length && !c.labels.some((id) => labelIds.includes(id))) return false
  if (c.kind && (c.kind === "people" ? kind === "channel" : kind !== c.kind)) return false
  if (c.turn) {
    // On ne répond pas à une newsletter, ni à soi-même.
    if (kind === "channel" || kind === "self") return false
    const writer = lastWriter(threads)
    if (!writer || mine.has(writer) !== (c.turn === "waiting")) return false
  }
  return true
}
