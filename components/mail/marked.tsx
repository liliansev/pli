import { markWords } from "@/lib/mail/excerpt"

/** Texte où les mots cherchés ressortent, comme passés au surligneur. */
export function Marked({ text, words }: { text: string; words: string[] }) {
  return markWords(text, words).map((part, i) =>
    part.hit ? <mark key={i} className="rounded-[3px] bg-signal/55 text-inherit dark:bg-signal/35">{part.text}</mark> : part.text,
  )
}
