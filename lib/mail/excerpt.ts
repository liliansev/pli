/** Un caractère donne toujours un caractère : les positions trouvées restent valables dans le texte d'origine. */
const fold = (text: string) =>
  Array.from(text, (c) => (c.length > 1 ? c : (c.normalize("NFD")[0] ?? c).toLowerCase()[0])).join("")

/** Les mots cherchés, sans les opérateurs Gmail (`from:`, `has:`…) ni les exclusions. */
export function searchWords(query: string) {
  const words = query.match(/-?\w+:"[^"]*"|-?\w+:\S+|-?"[^"]*"|\S+/g) ?? []
  return [...new Set(
    words
      .filter((w) => !w.startsWith("-") && !/^\w+:/.test(w) && !/^(OR|AND|AROUND)$/.test(w))
      .map((w) => fold(w.replace(/["(){}]/g, "")))
      .filter((w) => w.length > 1),
  )]
}

/** Découpe un texte autour des mots trouvés, pour les surligner. */
export function markWords(text: string, words: string[]): { text: string; hit: boolean }[] {
  if (!words.length) return [{ text, hit: false }]
  const flat = fold(text)
  const parts: { text: string; hit: boolean }[] = []
  let at = 0
  while (at < text.length) {
    let start = -1
    let length = 0
    for (const word of words) {
      const found = flat.indexOf(word, at)
      if (found >= 0 && (start < 0 || found < start || (found === start && word.length > length))) {
        start = found
        length = word.length
      }
    }
    if (start < 0) break
    if (start > at) parts.push({ text: text.slice(at, start), hit: false })
    parts.push({ text: text.slice(start, start + length), hit: true })
    at = start + length
  }
  if (at < text.length) parts.push({ text: text.slice(at), hit: false })
  return parts
}

export const hasWord = (text: string, words: string[]) => {
  const flat = fold(text)
  return words.some((w) => flat.includes(w))
}

/** Le passage qui contient le premier mot trouvé, coupé proprement. */
export function excerptAround(text: string, words: string[]) {
  const clean = text.replace(/\s+/g, " ").trim()
  const flat = fold(clean)
  const at = Math.min(...words.map((w) => flat.indexOf(w)).filter((i) => i >= 0))
  if (!Number.isFinite(at)) return null
  if (at < 24) return clean.slice(0, 160)
  const start = clean.indexOf(" ", at - 20)
  return `… ${clean.slice(start >= 0 && start < at ? start + 1 : at, at + 140)}`
}
