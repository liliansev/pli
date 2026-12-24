import type { Address, Attachment, Message, MessageMeta, RawMessage, RawPart, RawThread, Thread, ThreadSummary } from "./types"

export const META_HEADERS = [
  "From", "To", "Cc", "Subject", "Date", "List-Id", "List-Unsubscribe", "Precedence", "Auto-Submitted",
]

export function header(part: RawPart | undefined, name: string) {
  const wanted = name.toLowerCase()
  return part?.headers?.find((h) => h.name.toLowerCase() === wanted)?.value ?? ""
}

/** Découpe « "Doe, Jane" <jane@x.fr>, bob@y.fr » sans casser les virgules entre guillemets. */
export function parseAddresses(value: string): Address[] {
  if (!value.trim()) return []
  const chunks: string[] = []
  let current = ""
  let quoted = false
  let angle = false
  for (let i = 0; i < value.length; i++) {
    const char = value[i]
    if (char === "\\" && quoted) {
      current += char + (value[++i] ?? "")
      continue
    }
    if (char === '"') quoted = !quoted
    else if (char === "<" && !quoted) angle = true
    else if (char === ">" && !quoted) angle = false
    if (char === "," && !quoted && !angle) {
      chunks.push(current)
      current = ""
    } else current += char
  }
  chunks.push(current)

  return chunks.flatMap((chunk) => {
    const match = chunk.match(/^\s*(.*?)\s*<([^<>]+)>\s*$/s)
    const email = (match ? match[2] : chunk).trim().toLowerCase()
    if (!email.includes("@")) return []
    const name = (match?.[1] ?? "").replace(/^"|"$/g, "").replace(/\\(.)/g, "$1").trim()
    return [{ name: name.toLowerCase() === email ? "" : name, email }]
  })
}

function decodeEntities(value: string) {
  return value
    .replace(/&#(\d+);/g, (_, code: string) => String.fromCodePoint(Number(code)))
    .replace(/&quot;/g, '"')
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&")
    // Les newsletters remplissent l'aperçu de caractères invisibles.
    .replace(/[\u034f\u00ad\u200b-\u200f\u2060\ufeff\u2007]+/g, "")
    .replace(/\s+/g, " ")
    .trim()
}

const QUOTE_HEADER = /\s+(?:Le|On)\s.{0,24}\d{1,2}.{0,16}\d{4}.{0,140}?(?:a écrit|wrote)\s?(?::.*)?$/u
/** Gmail coupe l'aperçu vers 200 caractères, parfois au milieu de l'en-tête de citation. */
const CUT_QUOTE_HEADER = /\s+(?:Le|On)\s(?:lun|mar|mer|jeu|ven|sam|dim|Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*[.,]*\s[^!?]{0,30}\d{4}(?:\sà|\sat|,)\s\d{1,2}:\d{2}[^!?]*$/u

/** Même chose pour Outlook : « De : … Envoyé : … », sauf dans un message transféré. */
const OUTLOOK_HEADER = /(?<!-)\s+(?:De|From)\s?:\s.{0,160}?(?:Envoyé|Sent|Date)\s?:.*$/u

/** Aperçu sans l'en-tête « Le … a écrit : » qui précède le message cité. */
export function cleanSnippet(value: string) {
  const text = decodeEntities(value)
  const cut = text.replace(QUOTE_HEADER, "").replace(OUTLOOK_HEADER, "")
  return cut === text && text.length > 150 ? text.replace(CUT_QUOTE_HEADER, "") : cut
}

/** Gmail colle la signature au texte : dans mes propres messages, elle n'apprend rien. */
const SIGNATURE = /\s*(^|\s)-- .*$/

const ROBOT = /^(no-?reply|ne-?pas-?repondre|do-?not-?reply|notifications?|newsletter|news|mailer-daemon|bounce|alerts?|updates?)([+._-].*)?@/i

export function toMeta(raw: RawMessage): MessageMeta {
  const head = raw.payload
  const from = parseAddresses(header(head, "From"))[0] ?? { name: "Expéditeur inconnu", email: "inconnu@invalid" }
  const auto = header(head, "Auto-Submitted")
  const snippet = cleanSnippet(raw.snippet ?? "")
  return {
    id: raw.id,
    threadId: raw.threadId,
    labelIds: raw.labelIds ?? [],
    date: Number(raw.internalDate ?? 0),
    from,
    to: parseAddresses(header(head, "To")),
    cc: parseAddresses(header(head, "Cc")),
    subject: header(head, "Subject").trim(),
    snippet: raw.labelIds?.some((l) => l === "SENT" || l === "DRAFT") ? snippet.replace(SIGNATURE, "") : snippet,
    bulk: Boolean(
      header(head, "List-Id") ||
        header(head, "List-Unsubscribe") ||
        /bulk|list|junk/i.test(header(head, "Precedence")) ||
        (auto && !/^no$/i.test(auto)) ||
        ROBOT.test(from.email),
    ),
  }
}

export function toSummary(raw: RawThread): ThreadSummary {
  return { id: raw.id, historyId: raw.historyId, messages: (raw.messages ?? []).map(toMeta).sort((a, b) => a.date - b.date) }
}

function decodeBody(part: RawPart) {
  if (!part.body?.data) return ""
  const bytes = Buffer.from(part.body.data, "base64url")
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes)
  } catch {
    const charset = header(part, "Content-Type").match(/charset="?([^";\s]+)/i)?.[1] ?? "windows-1252"
    try {
      return new TextDecoder(charset).decode(bytes)
    } catch {
      return bytes.toString("latin1")
    }
  }
}

const REACTION_TYPE = "text/vnd.google.email-reaction+json"

function parseReaction(json: string) {
  try {
    const data = JSON.parse(json) as { emoji?: unknown; version?: unknown }
    return data.version === 1 && typeof data.emoji === "string" && data.emoji ? data.emoji : undefined
  } catch {
    return undefined
  }
}

function parseUnsubscribe(value: string): Message["unsubscribe"] {
  const targets = [...value.matchAll(/<([^>]+)>/g)].map((m) => m[1].trim())
  const url = targets.find((t) => /^https:\/\//i.test(t))
  const mailto = targets.find((t) => /^mailto:/i.test(t))
  return url || mailto ? { url, mailto } : undefined
}

export function toMessage(raw: RawMessage): Message {
  const texts: string[] = []
  const htmls: string[] = []
  const attachments: Attachment[] = []
  let reaction: string | undefined

  const walk = (part: RawPart) => {
    const mime = (part.mimeType ?? "").toLowerCase()
    if (part.parts?.length) {
      part.parts.forEach(walk)
      return
    }
    const cid = header(part, "Content-ID").replace(/^<|>$/g, "")
    const disposition = header(part, "Content-Disposition")
    const isFile = Boolean(part.filename) || /^attachment/i.test(disposition)
    if (mime === REACTION_TYPE && !isFile) reaction = parseReaction(decodeBody(part))
    else if (mime === "text/plain" && !isFile) texts.push(decodeBody(part))
    else if (mime === "text/html" && !isFile) htmls.push(decodeBody(part))
    else if (part.body?.attachmentId) {
      attachments.push({
        id: part.body.attachmentId,
        messageId: raw.id,
        name: part.filename || `piece-jointe.${mime.split("/")[1] ?? "bin"}`,
        mime: mime || "application/octet-stream",
        size: part.body.size ?? 0,
        cid: cid || undefined,
        inline: Boolean(cid) && !/^attachment/i.test(disposition),
      })
    }
  }
  if (raw.payload) walk(raw.payload)

  const html = htmls.join("\n")
  return {
    ...toMeta(raw),
    bcc: parseAddresses(header(raw.payload, "Bcc")),
    replyTo: parseAddresses(header(raw.payload, "Reply-To")),
    rfcId: header(raw.payload, "Message-ID"),
    inReplyTo: header(raw.payload, "In-Reply-To"),
    text: texts.join("\n").replace(/\r\n/g, "\n"),
    html,
    // Une image « inline » que le HTML n'appelle jamais est en fait une vraie pièce jointe.
    attachments: attachments.map((a) => ({ ...a, inline: a.inline && html.includes(`cid:${a.cid}`) })),
    reaction,
    unsubscribe: parseUnsubscribe(header(raw.payload, "List-Unsubscribe")),
  }
}

export function toThread(raw: RawThread): Thread {
  return { id: raw.id, historyId: raw.historyId, messages: (raw.messages ?? []).map(toMessage).sort((a, b) => a.date - b.date) }
}
