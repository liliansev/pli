import "server-only"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import PostalMime from "postal-mime"
import type { GmailInit } from "@/lib/gmail/client"
import { GmailError } from "@/lib/gmail/error"
import { formatAddress } from "@/lib/mail/format"
import { header, parseAddresses } from "@/lib/gmail/parse"
import type { FilterRule, Label, RawMessage, RawPart, SendAs, Vacation } from "@/lib/gmail/types"
import { DRAFTS, LABELS, ME, REPLIES, THREADS, type SeedFile, type SeedMessage } from "./seed"

/** Une fausse boîte Gmail en mémoire. Elle répond avec les mêmes formes que l'API réelle. */
type Box = {
  messages: Map<string, RawMessage>
  files: Map<string, Buffer>
  drafts: Map<string, string>
  labels: Map<string, Label>
  filters: FilterRule[]
  vacation: Vacation
  sendAs: SendAs[]
  history: { id: number; threadId: string }[]
  historyId: number
  nextId: number
  replies: number
}

const store = globalThis as typeof globalThis & { __pliDemo?: Map<string, Box> }
const boxes = (store.__pliDemo ??= new Map<string, Box>())
const MAX_BOXES = 300
/** Les photos sont les mêmes pour tout le monde : une seule copie en mémoire. */
const pictures = new Map<string, Buffer>()

const encode = (value: string | Buffer) => Buffer.from(value).toString("base64url")
const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

function pdf(line: string) {
  const text = line.replace(/[()\\]/g, "\\$&")
  const stream = `BT /F1 20 Tf 60 760 Td (${text}) Tj ET`
  return Buffer.from(
    `%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n4 0 obj<</Length ${stream.length}>>stream\n${stream}\nendstream endobj\n5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Root 1 0 R>>`,
    "latin1",
  )
}

function newId(box: Box) {
  return (0x19a0000000 + box.nextId++).toString(16)
}

function touch(box: Box, threadId: string) {
  box.history.push({ id: ++box.historyId, threadId })
}

function filePart(box: Box, content: Buffer, name: string, mime: string, cid?: string): RawPart {
  const attachmentId = `att_${box.nextId++}`
  box.files.set(attachmentId, content)
  return {
    mimeType: mime,
    filename: name,
    headers: [
      { name: "Content-Disposition", value: `${cid ? "inline" : "attachment"}; filename="${name}"` },
      ...(cid ? [{ name: "Content-ID", value: `<${cid}>` }] : []),
    ],
    body: { attachmentId, size: content.length },
  }
}

function picture(name: string) {
  const content = pictures.get(name) ?? readFileSync(join(process.cwd(), "lib/gmail/demo/files", name))
  pictures.set(name, content)
  return content
}

/** Espaces insécables avant la ponctuation double, comme dans un texte français soigné. */
const french = (text: string) => text.replace(/ ([?!:;»])/g, "\u00a0$1").replace(/« /g, "«\u00a0")

function seedFile(box: Box, file: SeedFile) {
  const content = file.file ? picture(file.file) : pdf(file.pdf ?? "")
  return filePart(box, content, file.name, file.mime, file.cid)
}

const snippetOf = (text: string) => text.replace(/\s+/g, " ").trim().slice(0, 180)

function seedMessage(box: Box, title: string, threadId: string, first: boolean, raw: SeedMessage, labels: string[], previous: RawMessage[]): RawMessage {
  const subject = french(title)
  const seed = { ...raw, text: french(raw.text), html: raw.html?.replace(/>[^<]+</g, french) }
  const from = seed.from ?? ME
  const mine = from.email === ME.email
  const id = first ? threadId : newId(box)
  const target = seed.reactionTo === undefined ? previous.at(-1) : previous[seed.reactionTo]
  const parts: RawPart[] = [{ mimeType: "text/plain", filename: "", body: { data: encode(seed.text) } }]
  if (seed.emoji) {
    parts.push({ mimeType: "text/vnd.google.email-reaction+json", filename: "", body: { data: encode(JSON.stringify({ version: 1, emoji: seed.emoji })) } })
  }
  if (seed.html) parts.push({ mimeType: "text/html", filename: "", body: { data: encode(seed.html) } })
  for (const file of seed.files ?? []) parts.push(seedFile(box, file))
  const labelIds = [...labels, ...(seed.labels ?? [])]
  return {
    id,
    threadId,
    labelIds: mine ? [...labelIds.filter((l) => l !== "INBOX"), "SENT"] : labelIds,
    snippet: snippetOf(seed.text),
    internalDate: String(Date.now() - seed.ago * 60_000),
    payload: {
      mimeType: "multipart/mixed",
      headers: [
        { name: "From", value: formatAddress(from) },
        { name: "To", value: (seed.to ?? [ME]).map(formatAddress).join(", ") },
        ...(seed.cc ? [{ name: "Cc", value: seed.cc.map(formatAddress).join(", ") }] : []),
        { name: "Subject", value: previous.length ? `Re: ${subject}` : subject },
        { name: "Message-ID", value: `<${id}@pli.demo>` },
        ...(target ? [{ name: "In-Reply-To", value: `<${target.id}@pli.demo>` }] : []),
        ...Object.entries(seed.headers ?? {}).map(([name, value]) => ({ name, value })),
      ],
      parts,
    },
  }
}

function createBox(): Box {
  const box: Box = {
    messages: new Map(), files: new Map(), drafts: new Map(),
    labels: new Map(LABELS.map((l) => [l.id, { ...l, type: "user" as const }])),
    filters: [{ id: "filtre_1", criteria: { from: "billets@railia.example" }, action: { addLabelIds: ["Label_4"] } }],
    vacation: { enableAutoReply: false, responseSubject: "", responseBodyPlainText: "", restrictToContacts: false },
    sendAs: [{ sendAsEmail: ME.email, displayName: ME.name, signature: "<b>Camille Roche</b><br>Atelier Roche, design et web", isPrimary: true, isDefault: true }],
    history: [], historyId: 1000, nextId: 1, replies: 0,
  }
  for (const id of ["INBOX", "SPAM", "TRASH", "STARRED", "SENT", "DRAFT", "IMPORTANT", "UNREAD"]) {
    box.labels.set(id, { id, name: id, type: "system" })
  }
  for (const thread of THREADS) {
    const threadId = newId(box)
    const done: RawMessage[] = []
    thread.messages.forEach((seed, index) => {
      const labels = (thread.labels ?? []).filter((l) => l !== "STARRED")
      const message = seedMessage(box, thread.subject, threadId, index === 0, seed, labels, done)
      done.push(message)
      box.messages.set(message.id, message)
    })
  }
  for (const draft of DRAFTS) {
    const id = newId(box)
    box.messages.set(id, seedMessage(box, draft.subject, id, true, { from: ME, ...draft }, ["DRAFT"], []))
    const message = box.messages.get(id)
    if (message) message.labelIds = ["DRAFT"]
    box.drafts.set(`r${id}`, id)
  }
  return box
}

function getBox(id: string) {
  let box = boxes.get(id)
  if (!box) {
    if (boxes.size >= MAX_BOXES) boxes.delete(boxes.keys().next().value ?? "")
    box = createBox()
    boxes.set(id, box)
  }
  return box
}

/* --- Recherche : le sous-ensemble utile de la syntaxe Gmail --- */

function tokenize(query: string) {
  return query.match(/-?\w+:"[^"]*"|-?\w+:\S+|-?"[^"]*"|[^\s]+/g) ?? []
}

function textOf(message: RawMessage) {
  const part = message.payload?.parts?.find((p) => p.mimeType === "text/plain")
  return part?.body?.data ? Buffer.from(part.body.data, "base64url").toString() : ""
}

const fold = (value: string) => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/\u00a0/g, " ").toLowerCase()

/** Gmail compare les libellés sans majuscules, espaces ni barres. */
const dashed = (value: string) => fold(value).replace(/[\s/&|(){}"]/g, "-")

const AGES: Record<string, number> = { d: 1, m: 30, y: 365 }
const SIZES: Record<string, number> = { k: 1024, m: 1024 ** 2 }

/** « 7d », « 2m », « 1y » : la date limite. */
function since(value: string) {
  const [, count, unit] = value.match(/^(\d+)([dmy])$/) ?? []
  return count ? Date.now() - Number(count) * AGES[unit] * 86_400_000 : NaN
}

function bytes(value: string) {
  const [, count, unit] = value.match(/^(\d+)([km]?)b?$/) ?? []
  return count ? Number(count) * (SIZES[unit] ?? 1) : NaN
}

const weight = (message: RawMessage) => (message.payload?.parts ?? []).reduce((sum, part) => sum + (part.body?.size ?? part.body?.data?.length ?? 0), 0)

function matchTerm(box: Box, message: RawMessage, raw: string): boolean {
  if (raw.startsWith("-") && raw.length > 1) return !matchTerm(box, message, raw.slice(1))
  const [, field, quoted] = raw.match(/^(\w+):(.+)$/) ?? []
  const typed = fold((quoted ?? raw).replace(/^"|"$/g, ""))
  const value = typed === "me" && /^(from|to)$/i.test(field ?? "") ? ME.email : typed
  const labels = message.labelIds ?? []
  const head = (name: string) => fold(header(message.payload, name))
  switch (field?.toLowerCase()) {
    case "from": return head("From").includes(value)
    case "to": return `${head("To")} ${head("Cc")}`.includes(value)
    case "subject": return head("Subject").includes(value)
    case "in": return value === "anywhere" || labels.includes(value.toUpperCase())
    case "is": return value === "read" ? !labels.includes("UNREAD") : labels.includes(value.toUpperCase())
    case "has": return Boolean(message.payload?.parts?.some((p) => p.filename))
    case "newer_than": return Number(message.internalDate) >= since(value)
    case "older_than": return Number(message.internalDate) < since(value)
    case "larger": return weight(message) > bytes(value)
    case "smaller": return weight(message) < bytes(value)
    case "filename": return Boolean(message.payload?.parts?.some((p) => fold(p.filename ?? "").includes(value)))
    case "label": return labels.some((id) => dashed(box.labels.get(id)?.name ?? id) === dashed(value))
    default:
      return [head("From"), head("To"), head("Subject"), fold(textOf(message))].some((t) => t.includes(value))
  }
}

function matches(box: Box, message: RawMessage, query: string) {
  const groups = [...query.matchAll(/\{([^}]*)\}/g)].map((m) => tokenize(m[1]))
  const rest = tokenize(query.replace(/\{[^}]*\}/g, " "))
  return (
    rest.every((term) => matchTerm(box, message, term)) &&
    groups.every((group) => group.some((term) => matchTerm(box, message, term)))
  )
}

/* --- Envoi --- */

async function fromMime(box: Box, raw: string, threadId: string | undefined, labelIds: string[]): Promise<RawMessage> {
  const mail = await PostalMime.parse(Buffer.from(raw, "base64url"))
  const id = newId(box)
  const parts: RawPart[] = []
  if (mail.text) parts.push({ mimeType: "text/plain", filename: "", body: { data: encode(mail.text) } })
  if (mail.html) parts.push({ mimeType: "text/html", filename: "", body: { data: encode(mail.html) } })
  for (const file of mail.attachments) {
    const content = typeof file.content === "string" ? Buffer.from(file.content) : Buffer.from(new Uint8Array(file.content))
    if (file.mimeType.startsWith("text/vnd.google.email-reaction")) {
      parts.push({ mimeType: "text/vnd.google.email-reaction+json", filename: "", body: { data: encode(content) } })
    } else {
      parts.push(filePart(box, content, file.filename ?? "fichier", file.mimeType, file.disposition === "inline" ? file.contentId?.replace(/^<|>$/g, "") : undefined))
    }
  }
  const people = (list: typeof mail.to) =>
    (list ?? []).flatMap((a) => (a.address ? [formatAddress({ name: a.name ?? "", email: a.address })] : [])).join(", ")
  return {
    id,
    threadId: threadId ?? id,
    labelIds,
    snippet: snippetOf(mail.text ?? ""),
    internalDate: String(Date.now()),
    payload: {
      mimeType: "multipart/mixed",
      headers: [
        { name: "From", value: people(mail.from ? [mail.from] : []) || formatAddress(ME) },
        { name: "To", value: people(mail.to) },
        ...(mail.cc?.length ? [{ name: "Cc", value: people(mail.cc) }] : []),
        ...(mail.bcc?.length ? [{ name: "Bcc", value: people(mail.bcc) }] : []),
        { name: "Subject", value: mail.subject ?? "" },
        { name: "Message-ID", value: mail.messageId ?? `<${id}@pli.demo>` },
        ...(mail.inReplyTo ? [{ name: "In-Reply-To", value: mail.inReplyTo }] : []),
        ...(mail.references ? [{ name: "References", value: mail.references }] : []),
      ],
      parts,
    },
  }
}

/** Le correspondant répond quelques secondes plus tard, pour voir arriver un message. */
function answerLater(box: Box, sent: RawMessage) {
  const person = parseAddresses(header(sent.payload, "To"))[0]
  const isReaction = sent.payload?.parts?.some((p) => p.mimeType?.includes("email-reaction"))
  if (!person || isReaction || /notification|billets|repondre|bonjour@|coucou@/.test(person.email) || person.email === ME.email) return
  setTimeout(() => {
    const known = [...box.messages.values()].flatMap((m) => parseAddresses(header(m.payload, "From"))).find((a) => a.email === person.email && a.name)
    const text = REPLIES[box.replies++ % REPLIES.length]
    const thread = [...box.messages.values()].filter((m) => m.threadId === sent.threadId)
    const message = seedMessage(box, header(sent.payload, "Subject").replace(/^re:\s*/i, ""), sent.threadId, false, { from: known ?? person, to: [ME], ago: 0, text }, ["INBOX", "UNREAD"], thread)
    box.messages.set(message.id, message)
    touch(box, sent.threadId)
  }, 7000).unref()
}

/* --- Points d'entrée de l'API --- */

const missing = () => new GmailError(404, "Requested entity was not found.")

const strip = (message: RawMessage): RawMessage => ({ ...message, payload: { headers: message.payload?.headers } })

export async function demoRequest(boxId: string, path: string, init: GmailInit): Promise<unknown> {
  const box = getBox(boxId)
  const method = init.method ?? "GET"
  const query = init.query ?? {}
  const body = (init.mime
    ? init.mime.wrap({ raw: init.mime.raw.toString("base64url"), threadId: init.mime.threadId })
    : init.body ?? {}) as Record<string, never>
  // Un vrai réseau n'est jamais instantané : on garde les états de chargement honnêtes.
  await wait(method === "GET" ? 40 + Math.random() * 60 : 180)

  const [root, id, action, subId] = path.split("/").filter(Boolean).map(decodeURIComponent)
  /** Comme chez Gmail, le numéro de version d'un fil change à chaque modification. */
  const versionOf = (threadId: string) =>
    `${box.history.findLast((h) => h.threadId === threadId)?.id ?? 1}.${[...box.messages.values()].findLast((m) => m.threadId === threadId)?.id ?? 0}`
  const inThread = (threadId: string) => [...box.messages.values()].filter((m) => m.threadId === threadId)
  const relabel = (messages: RawMessage[], add: string[] = [], remove: string[] = []) => {
    if (!messages.length) throw missing()
    for (const message of messages) {
      message.labelIds = [...new Set([...(message.labelIds ?? []), ...add])].filter((l) => !remove.includes(l))
      touch(box, message.threadId)
    }
  }

  if (root === "profile") return { emailAddress: ME.email, historyId: String(box.historyId) }

  if (root === "history") {
    const since = Number(query.startHistoryId)
    const changed = box.history.filter((h) => h.id > since)
    return { historyId: String(box.historyId), history: changed.map((h) => ({ messages: [{ threadId: h.threadId }] })) }
  }

  if ((root === "threads" || root === "messages") && !id) {
    const text = String(query.q ?? "")
    const everywhere = Boolean(query.includeSpamTrash) || /\bin:(anywhere|spam|trash)\b/.test(text)
    const hits = [...box.messages.values()].filter((m) => {
      const labels = m.labelIds ?? []
      if (!everywhere && labels.some((l) => l === "SPAM" || l === "TRASH")) return false
      return (!query.labelIds || labels.includes(String(query.labelIds))) && matches(box, m, text)
    })
    hits.sort((a, b) => Number(b.internalDate) - Number(a.internalDate))
    if (root === "messages") return { messages: hits.slice(0, Number(query.maxResults ?? 100)).map((m) => ({ id: m.id, threadId: m.threadId })) }
    const ids = [...new Set(hits.map((m) => m.threadId))]
    const start = Number(query.pageToken ?? 0)
    const end = start + Number(query.maxResults ?? 40)
    return { threads: ids.slice(start, end).map((t) => ({ id: t, historyId: versionOf(t) })), nextPageToken: end < ids.length ? String(end) : undefined }
  }

  if (root === "threads" || root === "messages") {
    if (id === "send") {
      const sent = await fromMime(box, body.raw, body.threadId, ["SENT"])
      box.messages.set(sent.id, sent)
      touch(box, sent.threadId)
      answerLater(box, sent)
      return { id: sent.id, threadId: sent.threadId, labelIds: sent.labelIds }
    }
    if (id === "batchModify") {
      const ids = body.ids as string[]
      relabel(ids.flatMap((m) => box.messages.get(m) ?? []), body.addLabelIds, body.removeLabelIds)
      return undefined
    }
    const single = box.messages.get(id)
    const target = root === "threads" ? inThread(id) : single ? [single] : []
    if (!target.length) throw missing()
    if (action === "attachments") {
      const file = box.files.get(subId)
      if (!file) throw missing()
      return { size: file.length, data: file.toString("base64url") }
    }
    if (action === "modify") relabel(target, body.addLabelIds, body.removeLabelIds)
    if (action === "trash") relabel(target, ["TRASH"], ["INBOX"])
    if (action === "untrash") relabel(target, [], ["TRASH"])
    if (method === "DELETE") {
      for (const message of target) {
        box.messages.delete(message.id)
        touch(box, message.threadId)
      }
      return undefined
    }
    const out = query.format === "metadata" ? target.map(strip) : target
    return root === "threads" ? { id, historyId: versionOf(id), messages: out } : out[0]
  }

  if (root === "drafts") {
    if (id === "send") {
      const old = box.drafts.get(body.id)
      if (!old) throw missing()
      box.drafts.delete(body.id)
      box.messages.delete(old)
      return demoRequest(boxId, "/messages/send", { ...init, mime: init.mime && { ...init.mime, wrap: (m) => m } })
    }
    if (method === "POST" || method === "PUT") {
      const previous = method === "PUT" ? box.drafts.get(id) : undefined
      if (method === "PUT" && !previous) throw missing()
      if (previous) box.messages.delete(previous)
      const draft = body.message as { raw: string; threadId?: string }
      const message = await fromMime(box, draft.raw, draft.threadId, ["DRAFT"])
      box.messages.set(message.id, message)
      const draftId = method === "PUT" ? id : `r${message.id}`
      box.drafts.set(draftId, message.id)
      return { id: draftId }
    }
    if (!id) {
      const ids = [...box.drafts.keys()].toReversed()
      const start = Number(query.pageToken ?? 0)
      const end = start + Number(query.maxResults ?? 20)
      return { drafts: ids.slice(start, end).map((d) => ({ id: d })), nextPageToken: end < ids.length ? String(end) : undefined }
    }
    const messageId = box.drafts.get(id)
    if (!messageId) throw missing()
    if (method === "DELETE") {
      box.drafts.delete(id)
      box.messages.delete(messageId)
      return undefined
    }
    return { id, message: box.messages.get(messageId) }
  }

  if (root === "labels") {
    if (!id && method === "GET") return { labels: [...box.labels.values()] }
    if (!id) {
      const name = String(body.name)
      if ([...box.labels.values()].some((l) => fold(l.name) === fold(name))) throw new GmailError(409, "Label name exists or conflicts")
      const label: Label = { id: `Label_${100 + box.nextId++}`, name, type: "user", color: body.color }
      box.labels.set(label.id, label)
      return label
    }
    const label = box.labels.get(id)
    if (!label) throw missing()
    if (method === "PATCH") Object.assign(label, body)
    if (method === "DELETE") {
      box.labels.delete(id)
      for (const message of box.messages.values()) message.labelIds = message.labelIds?.filter((l) => l !== id)
      return undefined
    }
    const all = [...box.messages.values()].filter((m) => m.labelIds?.includes(id))
    const unread = all.filter((m) => m.labelIds?.includes("UNREAD"))
    return { ...label, messagesTotal: all.length, threadsUnread: new Set(unread.map((m) => m.threadId)).size }
  }

  if (root === "settings") {
    if (id === "vacation") {
      if (method === "PUT") box.vacation = body as unknown as Vacation
      return box.vacation
    }
    if (id === "sendAs") {
      const alias = box.sendAs.find((s) => s.sendAsEmail === action)
      if (alias && method === "PATCH") return Object.assign(alias, body)
      return { sendAs: box.sendAs }
    }
    if (id === "filters") {
      if (method === "POST") {
        const rule = { id: `filtre_${box.nextId++}`, ...(body as unknown as Omit<FilterRule, "id">) }
        box.filters.push(rule)
        return rule
      }
      if (method === "DELETE") {
        box.filters = box.filters.filter((f) => f.id !== action)
        return undefined
      }
      return { filter: box.filters }
    }
  }
  throw missing()
}
