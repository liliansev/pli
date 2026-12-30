import type { Address, Label, MessageMeta, ThreadSummary } from "@/lib/gmail/types"
import { displayName, stripSubjectPrefix } from "@/lib/mail/format"

/* --- Dossiers --- */

export const SYSTEM_VIEWS = {
  INBOX: { title: "Discussions", label: "INBOX" },
  STARRED: { title: "Favoris", label: "STARRED" },
  SENT: { title: "Envoyés", label: "SENT" },
  DRAFT: { title: "Brouillons", label: "DRAFT" },
  ARCHIVE: { title: "Archives", q: "-in:inbox -in:sent -in:draft" },
  SPAM: { title: "Spam", label: "SPAM" },
  TRASH: { title: "Corbeille", label: "TRASH" },
} as const satisfies Record<string, { title: string; label?: string; q?: string }>

export type SystemView = keyof typeof SYSTEM_VIEWS

export const isSystemView = (id: string): id is SystemView => id in SYSTEM_VIEWS

export function viewTitle(id: string, labels: Label[]) {
  return isSystemView(id) ? SYSTEM_VIEWS[id].title : (labels.find((l) => l.id === id)?.name.split("/").at(-1) ?? "Libellé")
}

export function viewQuery(id: string): { label?: string; q?: string } {
  if (id === "ALL") return {}
  if (!isSystemView(id)) return { label: id }
  return id === "ARCHIVE" ? { q: SYSTEM_VIEWS.ARCHIVE.q } : { label: id }
}

const HIDDEN = ["TRASH", "SPAM"]
const has = (message: MessageMeta, label: string) => message.labelIds.includes(label)
const visible = (message: MessageMeta) => !HIDDEN.some((l) => has(message, l))

/** Messages à montrer dans un dossier : la corbeille et le spam ne débordent jamais ailleurs. */
export const shownIn = (viewId: string) => (message: MessageMeta) =>
  !has(message, "DRAFT") && (HIDDEN.includes(viewId) ? has(message, viewId) : visible(message))

export function threadInView(thread: ThreadSummary, viewId: string, searching = false) {
  const messages = thread.messages.filter(shownIn(viewId))
  if (!messages.length) return false
  if (searching || viewId === "ALL" || HIDDEN.includes(viewId)) return true
  if (viewId === "ARCHIVE") return !messages.some((m) => has(m, "INBOX")) && messages.some((m) => !has(m, "SENT"))
  return messages.some((m) => has(m, viewId))
}

/* --- Regroupement : une discussion = un correspondant --- */

export type ConversationKind = "person" | "group" | "channel" | "self"

export type Conversation = {
  key: string
  kind: ConversationKind
  title: string
  people: Address[]
  threads: ThreadSummary[]
  last: MessageMeta
  subject: string
  unread: number
  starred: boolean
  labelIds: string[]
  /** Pendant une recherche : le message trouvé, qui n'est pas forcément le dernier. */
  hit?: MessageMeta
}

export type Grouping = "person" | "subject"

function identify(thread: ThreadSummary, mine: Set<string>) {
  const people = new Map<string, Address>()
  let wrote = false
  let bulkSender: Address | undefined
  for (const message of thread.messages) {
    if (mine.has(message.from.email)) wrote = true
    else if (message.bulk) bulkSender = message.from
    for (const address of [message.from, ...message.to, ...message.cc]) {
      if (mine.has(address.email)) continue
      const known = people.get(address.email)
      if (!known?.name) people.set(address.email, address)
    }
  }
  if (bulkSender && !wrote) return { key: `c:${bulkSender.email}`, kind: "channel" as const, people: [bulkSender] }
  const list = [...people.values()]
  if (!list.length) return { key: "self", kind: "self" as const, people: [] }
  if (list.length === 1) return { key: `p:${list[0].email}`, kind: "person" as const, people: list }
  return { key: `g:${list.map((p) => p.email).sort().join("+")}`, kind: "group" as const, people: list }
}

export const conversationKey = (thread: ThreadSummary, mine: Set<string>, grouping: Grouping) =>
  grouping === "subject" ? `t:${thread.id}` : identify(thread, mine).key

const firstName = (address: Address) => displayName(address).split(" ")[0]

export function peopleTitle(kind: ConversationKind, people: Address[]) {
  if (kind === "self") return "Mes notes"
  if (kind === "group") {
    const names = people.map(firstName)
    return names.length > 3 ? `${names.slice(0, 3).join(", ")} +${names.length - 3}` : names.join(", ")
  }
  return displayName(people[0])
}

export function groupThreads(threads: ThreadSummary[], mine: Set<string>, grouping: Grouping, viewId: string): Conversation[] {
  const groups = new Map<string, Conversation>()
  const shown = shownIn(viewId)
  for (const thread of threads) {
    const messages = thread.messages.filter(shown)
    // « Envoyés » montre ce que j'ai écrit, pas la réponse reçue depuis.
    const last = messages.findLast((m) => viewId !== "SENT" || has(m, "SENT"))
    if (!last) continue
    const { key: personKey, kind, people } = identify({ ...thread, messages }, mine)
    const key = grouping === "subject" ? `t:${thread.id}` : personKey
    const subject = stripSubjectPrefix(last.subject) || "Sans objet"
    const unread = viewId === "SENT" ? 0 : messages.filter((m) => has(m, "UNREAD")).length
    const starred = messages.some((m) => has(m, "STARRED"))
    const labelIds = messages.flatMap((m) => m.labelIds)
    const group = groups.get(key)
    if (!group) {
      groups.set(key, {
        key, kind, people, last, subject, unread, starred, labelIds,
        title: grouping === "subject" ? subject : peopleTitle(kind, people),
        threads: [thread],
      })
      continue
    }
    group.threads.push(thread)
    group.unread += unread
    group.starred ||= starred
    group.labelIds.push(...labelIds)
    if (last.date > group.last.date) Object.assign(group, { last, subject })
    if (!group.people[0]?.name && people[0]?.name) Object.assign(group, { people, title: peopleTitle(kind, people) })
  }
  return [...groups.values()]
    .map((g) => ({ ...g, labelIds: [...new Set(g.labelIds)] }))
    .sort((a, b) => b.last.date - a.last.date)
}

/** Requête Gmail qui retrouve tous les échanges avec ces personnes. */
export function historyQuery(conversation: Pick<Conversation, "kind" | "people">) {
  if (conversation.kind === "self") return "from:me to:me"
  if (conversation.kind === "channel") return `from:${conversation.people[0].email}`
  return conversation.people.map((p) => `{from:${p.email} to:${p.email}}`).join(" ")
}
