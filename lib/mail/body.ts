import type { Message } from "@/lib/gmail/types"
import { fullDate } from "@/lib/mail/dates"

export type Segment = { text: string; href?: string; bold?: boolean; italic?: boolean; strike?: boolean }
export type Body =
  | { kind: "text"; segments: Segment[]; plain: string; hasMore: boolean; forwarded: boolean; emojiOnly: boolean }
  | { kind: "rich" }

const QUOTE_SELECTOR = [
  ".gmail_quote", ".gmail_quote_container", ".gmail_extra", "blockquote[type=cite]", ".moz-cite-prefix", ".yahoo_quoted", ".protonmail_quote",
].join(",")
const SIGNATURE_SELECTOR = [
  ".gmail_signature", ".gmail_signature_prefix", ".moz-signature", ".protonmail_signature_block", "#Signature", "#ms-outlook-mobile-signature",
].join(",")

/** Lignes qui annoncent une citation dans un texte brut. */
const QUOTE_START = [
  /^\s*Le\s.{6,120}\sa écrit\s*:?\s*$/i,
  /^\s*On\s.{6,120}\swrote\s*:\s*$/i,
  /^\s*-{2,}\s*(Original Message|Message d'origine|Message original|Forwarded message|Message transféré)\s*-{2,}/i,
  /^_{20,}\s*$/,
]
const SIGNATURE_START = /^-- $/

const FORWARDED = /-{3,}\s*(Forwarded message|Message transféré)\s*-{3,}/i

/** Outlook ne balise pas l'historique : il pose un en-tête « De, Envoyé, À, Objet », puis tout le reste. */
const OUTLOOK_START = '[id$="appendonsend"],[id$="divRplyFwdMsg"]'
const isHeader = (text: string) =>
  /^[\s*]*(De|From)[\s*]*:/i.test(text) && /(Envoyé|Sent|Date)[\s*]*:/i.test(text.slice(0, 600)) && /(Objet|Subject)[\s*]*:/i.test(text.slice(0, 1200))
const ATTRIBUTION = /^\s*(Le|On)\s[^]{6,200}\s(a écrit|wrote)\s*:?\s*$/i
/** Un formulaire de contact aussi peut lister « De, Date, Objet » : on ne coupe que dans une réponse ou un transfert. */
const ANSWER = /^\s*(re|r|ré|rép|aw|tr|fw|fwd|wg)\s*:/i
const TRANSFER = /^\s*(tr|fw|fwd|wg)\s*:/i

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

/** Retire du message l'historique cité, et rend son texte. */
function takeHistory(doc: Document, subject: string) {
  const history: string[] = []
  const start =
    doc.querySelector(OUTLOOK_START) ??
    (ANSWER.test(subject)
      ? [...doc.querySelectorAll("p,div,td")].find((block) => {
          if (!/^[\s*]*(De|From)[\s*]*:/i.test(block.textContent ?? "")) return false
          // L'en-tête tient dans un bloc, ou sur une ligne par paragraphe.
          let text = block.textContent ?? ""
          for (let next = block.nextElementSibling, i = 0; next && i < 5; next = next.nextElementSibling, i++) text += `\n${next.textContent ?? ""}`
          return isHeader(text)
        })
      : undefined)
  if (start && doc.body.lastChild) {
    const rest = doc.createRange()
    rest.setStartBefore(start)
    rest.setEndAfter(doc.body.lastChild)
    history.push(textOf(rest.extractContents()))
  }
  const quotes = doc.querySelectorAll(QUOTE_SELECTOR)
  const forwarded = (Boolean(start) && TRANSFER.test(subject)) || [...quotes].some((n) => FORWARDED.test(n.textContent ?? ""))
  quotes.forEach((n) => {
    if (!n.parentElement?.closest(QUOTE_SELECTOR)) history.push(textOf(n))
  })
  quotes.forEach((n) => n.remove())
  // « Le … a écrit : » suivi d'une citation sans marque particulière.
  doc.querySelectorAll("blockquote").forEach((quote) => {
    const intro = quote.previousElementSibling
    if (!intro || !ATTRIBUTION.test(intro.textContent ?? "")) return
    history.push(`${textOf(intro)}\n${textOf(quote)}`)
    intro.remove()
    quote.remove()
  })
  return { forwarded, history: history.join("\n") }
}

/** Dans Outlook, un paragraphe est une simple ligne : l'espace vient d'un paragraphe vide. */
const isLine = (node: HTMLElement) => /\bx?_?Mso/.test(node.className) || /margin(-bottom)?:\s*0/.test(node.getAttribute("style") ?? "")

type Source = { segments: Segment[]; forwarded: boolean; hasMore: boolean; history: string }

/** `signed` : garder la signature, pour la lecture en entier. */
function fromHtml(html: string, subject: string, signed: boolean): Source {
  const doc = new DOMParser().parseFromString(html, "text/html")
  doc.querySelectorAll("style,script,title,head,template").forEach((n) => n.remove())
  const { forwarded, history } = takeHistory(doc, subject)
  const signatures = doc.querySelectorAll(SIGNATURE_SELECTOR)
  if (!signed) signatures.forEach((n) => n.remove())
  return { segments: flatten(doc.body), forwarded, history, hasMore: Boolean(history.trim()) || signatures.length > 0 }
}

const textOf = (node: Node) => flatten(node).map((s) => s.text).join("")

/** Met à plat un morceau d'e-mail : du texte, ses liens et ses emphases. */
function flatten(root: Node): Segment[] {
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
    if (node.tagName === "P" && (!isLine(node) || !node.textContent?.trim())) push("\n", {})
  }
  if (root instanceof HTMLElement) walk(root, {})
  else root.childNodes.forEach((child) => walk(child, {}))
  return segments
}

function fromText(text: string, subject: string, signed: boolean): Source {
  const lines = text.split("\n")
  const answer = ANSWER.test(subject)
  const start = lines.findIndex((line, i) =>
    QUOTE_START.some((r) => r.test(line)) ||
    QUOTE_START.slice(0, 2).some((r) => r.test(`${line} ${lines[i + 1] ?? ""}`)) ||
    (answer && startsHeader(lines, i)))
  let end = start < 0 ? lines.length : start
  while (end && /^\s*(>.*)?$/.test(lines[end - 1])) end--
  const history = lines.slice(end).join("\n")
  const signature = lines.slice(0, end).findIndex((line) => SIGNATURE_START.test(line))
  const kept = lines.slice(0, signature < 0 || signed ? end : signature)
  return {
    segments: [{ text: kept.join("\n").trimEnd() }],
    forwarded: FORWARDED.test(text) || (start >= 0 && TRANSFER.test(subject) && startsHeader(lines, start)),
    hasMore: Boolean(history.trim()) || signature >= 0,
    history,
  }
}

const startsHeader = (lines: string[], i: number) => /^[\s*>]*(De|From)[\s*]*:/i.test(lines[i]) && isHeader(lines.slice(i, i + 8).join("\n").replace(/^[> ]+/gm, ""))

/* --- Lecture en entier : le message, sa signature, puis les messages cités un par un --- */

export type Quoted = { who: string; /** Vide quand l'e-mail cité ne donne que le nom. */ email: string; when: string; segments: Segment[] }
export type Letter = { segments: Segment[]; history: Quoted[] }

const nameOnly = (value: string) => value.replace(/\s*[<[(]?(?:mailto:)?[^\s<[(]+@[^\s>\])]+[>\])]*/g, "").replace(/["*]/g, "").trim() || value.replace(/[<>"*]/g, "").trim()

const emailOnly = (value: string) => value.match(/[^\s<>[\]():;,"*]+@[^\s<>[\]():;,"*]+/)?.[0].toLowerCase() ?? ""

/** Une date anglaise est redite en français ; les autres restent telles qu'écrites. */
function quotedDate(value: string) {
  const english = /\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)/.test(value) && /\d{4}/.test(value)
  const date = english ? new Date(value.replace(/\bat\b/g, " ")) : null
  return date && !Number.isNaN(date.getTime()) ? fullDate(date.getTime()) : value.replace(/\*/g, "").trim()
}

const INTRO = /^(?:Le|On)\s+(.*?\d{1,2}\s?[:h]\s?\d{2}(?::\d{2})?(?:\s?[AP]M)?),?\s+(.+?)\s+(?:a écrit|wrote)\s*:?\s*$/i

function splitHistory(text: string): Quoted[] {
  const lines = text.replace(/\u00a0/g, " ").split("\n").map((l) => l.replace(/^(\s*>)+\s?/, "").trimEnd())
  const parts: { who: string; email: string; when: string; lines: string[] }[] = [{ who: "", email: "", when: "", lines: [] }]
  for (let i = 0; i < lines.length; i++) {
    if (FORWARDED.test(lines[i]) || QUOTE_START.slice(2).some((r) => r.test(lines[i]))) continue
    if (startsHeader(lines, i)) {
      let last = i
      let when = ""
      for (let j = i; j < Math.min(lines.length, i + 8); j++) {
        when ||= lines[j].match(/^[\s*]*(?:Envoyé|Sent|Date)[\s*]*:(.*)$/i)?.[1] ?? ""
        if (/^[\s*]*(Objet|Subject)[\s*]*:/i.test(lines[j])) last = j
      }
      const who = lines[i].replace(/^[^:]*:/, "")
      parts.push({ who: nameOnly(who), email: emailOnly(who), when: quotedDate(when), lines: [] })
      i = last
      continue
    }
    // L'annonce est souvent coupée sur deux ou trois lignes.
    const span = /^\s*(Le|On)\s/.test(lines[i]) ? [1, 2, 3].find((n) => INTRO.test(lines.slice(i, i + n).join(" ").trim())) : undefined
    if (span) {
      const [, when, who] = lines.slice(i, i + span).join(" ").trim().match(INTRO) ?? []
      parts.push({ who: nameOnly(who), email: emailOnly(who), when: quotedDate(when), lines: [] })
      i += span - 1
      continue
    }
    parts[parts.length - 1].lines.push(lines[i])
  }
  return parts
    .map(({ lines: body, ...from }) => ({ ...from, text: body.join("\n").replace(/\n\s*\n\s*(\n\s*)+/g, "\n\n").trim() }))
    .filter((p) => p.text)
    .map(({ text: body, ...from }) => ({ ...from, segments: linkify({ text: body }) }))
}

/** Pour un message écrit à la main. Une newsletter se lit dans sa mise en page. */
export function readLetter(message: Message): Letter | null {
  if (isRich(message)) return null
  const source = read(message, true)
  return source.forwarded ? null : { segments: tidy(source.segments).flatMap(linkify), history: splitHistory(source.history) }
}

/** Mise en page (newsletter, billet, facture) ou simple message écrit à la main ? */
function isRich(message: Message) {
  if (!message.html) return false
  const doc = new DOMParser().parseFromString(message.html, "text/html")
  takeHistory(doc, message.subject)
  doc.querySelectorAll(SIGNATURE_SELECTOR).forEach((n) => n.remove())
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

const read = (message: Message, signed: boolean) =>
  message.html ? fromHtml(message.html, message.subject, signed) : fromText(message.text, message.subject, signed)

function tidy(source: Segment[]) {
  const segments = source.map((s) => ({ ...s, text: s.text.replace(/\u00a0/g, " ").replace(/\n{3,}/g, "\n\n") }))
  if (segments.length) {
    segments[0].text = segments[0].text.trimStart()
    segments[segments.length - 1].text = segments[segments.length - 1].text.trimEnd()
  }
  return segments
}

function parseBody(message: Message): Body {
  if (isRich(message)) return { kind: "rich" }
  const source = read(message, false)
  const segments = tidy(source.segments)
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
