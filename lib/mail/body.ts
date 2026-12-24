import type { Message } from "@/lib/gmail/types"

export type Segment = { text: string; href?: string; bold?: boolean; italic?: boolean; strike?: boolean }
export type Body =
  | { kind: "text"; segments: Segment[]; plain: string; hasMore: boolean; forwarded: boolean; emojiOnly: boolean }
  | { kind: "rich" }

const QUOTE_SELECTOR = [
  ".gmail_quote", ".gmail_quote_container", ".gmail_extra", ".gmail_signature", ".gmail_signature_prefix",
  "blockquote[type=cite]", "#appendonsend", "#divRplyFwdMsg", ".moz-cite-prefix", ".moz-signature",
  ".yahoo_quoted", ".protonmail_quote", ".protonmail_signature_block", "#Signature", "#ms-outlook-mobile-signature",
].join(",")

/** Lignes qui annoncent une citation dans un texte brut. */
const QUOTE_START = [
  /^\s*Le\s.{6,120}\sa écrit\s*:?\s*$/i,
  /^\s*On\s.{6,120}\swrote\s*:\s*$/i,
  /^\s*-{2,}\s*(Original Message|Message d'origine|Message original|Forwarded message|Message transféré)\s*-{2,}/i,
  /^_{20,}\s*$/,
  /^-- $/,
]

const FORWARDED = /-{3,}\s*(Forwarded message|Message transféré)\s*-{3,}/i

const BLOCKS = new Set([
  "P", "DIV", "LI", "TR", "H1", "H2", "H3", "H4", "H5", "H6", "BLOCKQUOTE", "UL", "OL", "TABLE", "SECTION", "ARTICLE", "PRE", "HR",
])
const URLS = /\b(?:https?:\/\/|www\.)[^\s<>"']+[^\s<>"'.,;:!?)\]}]/g

export const safeHref = (href: string) => (/^(https?:|mailto:|tel:)/i.test(href.trim()) ? href.trim() : undefined)

function linkify(segment: Segment): Segment[] {
  if (segment.href) return [segment]
  const out: Segment[] = []
  let index = 0
  for (const match of segment.text.matchAll(URLS)) {
    if (match.index > index) out.push({ ...segment, text: segment.text.slice(index, match.index) })
    out.push({ ...segment, text: match[0], href: match[0].startsWith("www.") ? `https://${match[0]}` : match[0] })
    index = match.index + match[0].length
  }
  if (index < segment.text.length) out.push({ ...segment, text: segment.text.slice(index) })
  return out
}

function fromHtml(html: string) {
  const doc = new DOMParser().parseFromString(html, "text/html")
  const before = doc.body.textContent?.trim().length ?? 0
  doc.querySelectorAll("style,script,title,head,template").forEach((n) => n.remove())
  const quotes = doc.querySelectorAll(QUOTE_SELECTOR)
  const forwarded = [...quotes].some((n) => FORWARDED.test(n.textContent ?? ""))
  quotes.forEach((n) => n.remove())
  const segments: Segment[] = []

  const push = (text: string, style: Omit<Segment, "text">) => {
    if (!text) return
    const last = segments.at(-1)
    if (last && last.href === style.href && last.bold === style.bold && last.italic === style.italic && last.strike === style.strike) last.text += text
    else segments.push({ text, ...style })
  }
  const breakLine = () => {
    const last = segments.at(-1)
    if (last && !last.text.endsWith("\n")) push("\n", {})
  }
  const walk = (node: Node, style: Omit<Segment, "text">) => {
    if (node.nodeType === Node.TEXT_NODE) {
      const text = (node.textContent ?? "").replace(/[\t\n\r ]+/g, " ")
      const atStart = !segments.length || segments.at(-1)?.text.endsWith("\n")
      push(atStart ? text.trimStart() : text, style)
      return
    }
    if (!(node instanceof HTMLElement)) return
    if (node.tagName === "BR") return push("\n", {})
    const block = BLOCKS.has(node.tagName)
    if (block) breakLine()
    if (node.tagName === "LI") push("• ", {})
    const next = { ...style }
    if (/^(B|STRONG)$/.test(node.tagName)) next.bold = true
    if (/^(I|EM)$/.test(node.tagName)) next.italic = true
    if (/^(S|DEL|STRIKE)$/.test(node.tagName)) next.strike = true
    if (node.tagName === "A") next.href = safeHref(node.getAttribute("href") ?? "") ?? next.href
    node.childNodes.forEach((child) => walk(child, next))
    if (block) breakLine()
    if (node.tagName === "P") push("\n", {})
  }
  walk(doc.body, {})
  return { segments, forwarded, hasMore: quotes.length > 0 && before > 0 }
}

function fromText(text: string) {
  const lines = text.split("\n")
  let end = lines.findIndex((line, i) => QUOTE_START.some((r) => r.test(line)) || QUOTE_START.slice(0, 2).some((r) => r.test(`${line} ${lines[i + 1] ?? ""}`)))
  if (end < 0) end = lines.length
  const kept = lines.slice(0, end)
  while (kept.length && /^\s*(>.*)?$/.test(kept[kept.length - 1])) kept.pop()
  return { segments: [{ text: kept.join("\n") }] as Segment[], forwarded: FORWARDED.test(text), hasMore: kept.length < lines.filter((l) => l.trim()).length }
}

/** Mise en page (newsletter, billet, facture) ou simple message écrit à la main ? */
function isRich(message: Message) {
  if (!message.html) return false
  const doc = new DOMParser().parseFromString(message.html, "text/html")
  doc.querySelectorAll(QUOTE_SELECTOR).forEach((n) => n.remove())
  const tables = doc.querySelectorAll("table").length
  const images = doc.querySelectorAll("img").length
  // Les signatures d'entreprise ont souvent un tableau et un logo : on est plus tolérant avec une personne.
  return message.bulk ? tables + images > 0 : tables > 3 || images > 3
}

const EMOJI_ONLY = /^(?:\p{Extended_Pictographic}|\p{Emoji_Component}|\u200d|\ufe0f|\s){1,24}$/u

const cache = new WeakMap<Message, Body>()

export function readBody(message: Message): Body {
  let body = cache.get(message)
  if (!body) cache.set(message, (body = parseBody(message)))
  return body
}

function parseBody(message: Message): Body {
  if (isRich(message)) return { kind: "rich" }
  const source = message.html ? fromHtml(message.html) : fromText(message.text)
  const segments = source.segments.map((s) => ({ ...s, text: s.text.replace(/\u00a0/g, " ").replace(/\n{3,}/g, "\n\n") }))
  if (segments.length) {
    segments[0].text = segments[0].text.trimStart()
    segments[segments.length - 1].text = segments[segments.length - 1].text.trimEnd()
  }
  const plain = segments.map((s) => s.text).join("").replace(/\n{3,}/g, "\n\n").trim()
  const emojiOnly = EMOJI_ONLY.test(plain) && /\p{Extended_Pictographic}/u.test(plain)
  return {
    kind: "text",
    plain,
    segments: segments.flatMap(linkify).filter((s) => s.text),
    hasMore: source.hasMore,
    // Sans ce repère, un « pour info » cacherait le message qu'il transmet.
    forwarded: source.forwarded,
    emojiOnly: emojiOnly && [...plain.replace(/\s/g, "")].length <= 8,
  }
}
