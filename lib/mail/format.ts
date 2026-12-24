import type { Address } from "@/lib/gmail/types"

export const escapeHtml = (value: string) =>
  value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")

/** Signature Gmail en texte simple. Navigateur seulement. */
export const htmlToPlain = (html: string) =>
  new DOMParser().parseFromString(html.replace(/<br\s*\/?>/gi, "\n").replace(/<\/(div|p|li|tr)>/gi, "\n"), "text/html").body.textContent?.replace(/\n{3,}/g, "\n\n").trim() ?? ""

export const URL_PATTERN = /\bhttps?:\/\/[^\s<>"']+[^\s<>"'.,;:!?)\]}]/g

/** Saisie façon messagerie (*gras*, _italique_, ~barré~, liens) vers le HTML envoyé. */
export function chatToHtml(text: string) {
  return text
    .split(/(\bhttps?:\/\/[^\s<>"']+[^\s<>"'.,;:!?)\]}])/g)
    .map((chunk, index) => {
      if (index % 2) return `<a href="${escapeHtml(chunk)}">${escapeHtml(chunk)}</a>`
      return escapeHtml(chunk)
        .replace(/(^|[\s(])\*(?=\S)([^*\n]+?)(?<=\S)\*(?=$|[\s).,;:!?])/g, "$1<b>$2</b>")
        .replace(/(^|[\s(])_(?=\S)([^_\n]+?)(?<=\S)_(?=$|[\s).,;:!?])/g, "$1<i>$2</i>")
        .replace(/(^|[\s(])~(?=\S)([^~\n]+?)(?<=\S)~(?=$|[\s).,;:!?])/g, "$1<s>$2</s>")
    })
    .join("")
    .replace(/\n/g, "<br>")
}

export const stripSubjectPrefix = (subject: string) =>
  subject.replace(/^(\s*(re|ré|fwd?|tr|aw|sv)\s*(\[\d+\])?\s*:\s*)+/i, "").trim()

export const displayName = (address: Address) => address.name || address.email.split("@")[0]

export const formatAddress = (address: Address) =>
  address.name ? `"${address.name.replace(/(["\\])/g, "\\$1")}" <${address.email}>` : address.email

export function formatSize(bytes: number) {
  if (bytes < 1024) return `${bytes} o`
  if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} Ko`
  return `${(bytes / 1024 / 1024).toLocaleString("fr-FR", { maximumFractionDigits: 1 })} Mo`
}
