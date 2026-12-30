"use client"

import { useId, useMemo, useRef, useState } from "react"
import { useQueryClient, type InfiniteData } from "@tanstack/react-query"
import { XIcon } from "lucide-react"
import { z } from "zod"
import { Button } from "@/components/ui/button"
import { MailAvatar } from "@/components/mail/avatar"
import { useMail } from "@/components/mail/context"
import { useThreads } from "@/hooks/use-mailbox"
import type { ThreadPage } from "@/lib/api"
import type { Address } from "@/lib/gmail/types"
import { displayName } from "@/lib/mail/format"
import { cn } from "@/lib/utils"

const email = z.email()
const plain = (text: string) => text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase()

/** Un prénom ou un nom qui commence pareil passe avant une ressemblance au milieu de l'adresse. */
function relevance({ name, email }: Address, query: string) {
  if (!query || plain(name).split(/[\s-]+/).some((word) => word.startsWith(query)) || plain(name).startsWith(query)) return 0
  if (email.startsWith(query)) return 1
  return plain(name).includes(query) || email.includes(query) ? 2 : 3
}

/** « Nom <adresse> », adresse seule, ou plusieurs collées d'un coup. */
export function parseAddresses(text: string): { valid: Address[]; rest: string } {
  const valid: Address[] = []
  const rest: string[] = []
  for (const part of text.split(/[,;\n]+/).map((p) => p.trim()).filter(Boolean)) {
    const match = part.match(/^"?([^"<]*)"?\s*<([^>]+)>$/)
    const address = { name: match?.[1].trim() ?? "", email: (match?.[2] ?? part).trim().toLowerCase() }
    if (email.safeParse(address.email).success) valid.push(address)
    else rest.push(part)
  }
  return { valid, rest: rest.join(", ") }
}

/** Les personnes déjà croisées dans la boîte servent de carnet d'adresses. */
function useContacts() {
  const { mine } = useMail()
  const client = useQueryClient()
  // Ouverte depuis les brouillons ou un libellé, la fenêtre a quand même besoin des gens de la boîte.
  const { threads } = useThreads("INBOX", "")
  return useMemo(() => {
    const seen = new Map<string, { address: Address; score: number }>()
    for (const root of ["threads", "history"]) {
      for (const [, data] of client.getQueriesData<InfiniteData<ThreadPage>>({ queryKey: [root] })) {
        for (const m of data?.pages.flatMap((p) => p.threads.flatMap((t) => t.messages)) ?? []) {
          const written = mine.has(m.from.email)
          for (const a of [m.from, ...m.to, ...m.cc]) {
            if (mine.has(a.email) || (m.bulk && a.email === m.from.email)) continue
            const known = seen.get(a.email) ?? { address: a, score: 0 }
            seen.set(a.email, { address: known.address.name ? known.address : a, score: known.score + (written ? 3 : 1) })
          }
        }
      }
    }
    return [...seen.values()].sort((a, b) => b.score - a.score).map((s) => s.address)
    // `threads` ne sert qu'à relancer le calcul quand la boîte arrive.
  }, [client, mine, threads])
}

type Props = {
  label: string
  value: Address[]
  onChange: (value: Address[]) => void
  text: string
  onText: (text: string) => void
  autoFocus?: boolean
  error?: string
  children?: React.ReactNode
}

export function Recipients({ label, value, onChange, text, onText, autoFocus, error, children }: Props) {
  const contacts = useContacts()
  const id = useId()
  const input = useRef<HTMLInputElement>(null)
  /** La liste se referme après un choix et se rouvre dès qu'on tape. */
  const [listing, setListing] = useState(false)
  /** Sans rien taper, aucune suggestion n'est choisie d'avance : Entrée ne doit pas surprendre. */
  const [picked, setIndex] = useState<number | null>(null)
  const index = picked ?? (text.trim() ? 0 : -1)
  const query = plain(text.trim())
  const taken = new Set(value.map((a) => a.email))
  const options = contacts
    .filter((c) => !taken.has(c.email))
    .map((address) => ({ address, rank: relevance(address, query) }))
    .filter((c) => c.rank < 3)
    .sort((a, b) => a.rank - b.rank)
    .slice(0, 6)
    .map((c) => c.address)
  const open = listing && options.length > 0

  const add = (list: Address[], rest = "") => {
    onChange([...value, ...list.filter((a) => !taken.has(a.email))])
    onText(rest)
    setIndex(null)
    setListing(false)
  }
  const commit = () => {
    const { valid, rest } = parseAddresses(text)
    if (valid.length) add(valid, rest)
    return valid.length > 0
  }

  return (
    <div className="relative border-b">
      <div className="flex min-h-12 items-start gap-2 px-4 py-1.5 duo:px-5" onClick={() => input.current?.focus()}>
        <label htmlFor={id} className="w-7 shrink-0 pt-2 text-sm text-muted-foreground">{label}</label>
        <div className="flex min-w-0 flex-1 flex-wrap items-center gap-1">
          {value.map((a) => (
            <span key={a.email} title={a.email} className="flex h-9 max-w-full items-center rounded-full bg-secondary pl-3 text-sm font-medium text-secondary-foreground mouse:h-8">
              <span className="truncate">{displayName(a)}</span>
              <Button type="button" variant="ghost" size="icon" className="relative size-9 rounded-full before:absolute before:-inset-[5px] mouse:size-8" aria-label={`Retirer ${displayName(a)}`} onClick={() => onChange(value.filter((v) => v.email !== a.email))}><XIcon className="size-3.5" /></Button>
            </span>
          ))}
          <input
            ref={input}
            id={id}
            type="text"
            inputMode="email"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            autoFocus={autoFocus}
            role="combobox"
            aria-expanded={open}
            aria-controls={`${id}-list`}
            aria-activedescendant={open && index >= 0 ? `${id}-${index}` : undefined}
            aria-invalid={Boolean(error)}
            aria-describedby={error ? `${id}-error` : undefined}
            value={text}
            placeholder={value.length ? "" : "Nom ou adresse"}
            onChange={(e) => {
              const next = e.target.value
              setIndex(null)
              setListing(true)
              if (!/[,;\n]/.test(next)) return onText(next)
              const { valid, rest } = parseAddresses(next)
              if (valid.length) add(valid, rest)
              else onText(next)
            }}
            onFocus={() => setListing(true)}
            onBlur={() => {
              // Retirer la liste pendant que le focus change ferait croire à la fenêtre qu'il est perdu : elle le reprendrait.
              setTimeout(() => {
                setListing(false)
                commit()
              })
            }}
            onKeyDown={(e) => {
              if (e.key === "Escape" && open) {
                setListing(false)
              } else if (options.length && (e.key === "ArrowDown" || e.key === "ArrowUp")) {
                e.preventDefault()
                if (!open) return setListing(true)
                setIndex(e.key === "ArrowDown" ? (index + 1) % options.length : (Math.max(index, 0) - 1 + options.length) % options.length)
              } else if (e.key === "Enter" || (e.key === "Tab" && (text.trim() || picked !== null))) {
                if (parseAddresses(text).valid.length) {
                  e.preventDefault()
                  commit()
                } else if (open && options[index]) {
                  e.preventDefault()
                  add([options[index]])
                } else if (e.key === "Enter") e.preventDefault()
              } else if (e.key === "Backspace" && !text && value.length) onChange(value.slice(0, -1))
            }}
            className={cn("relative h-9 flex-1 bg-transparent text-base outline-none placeholder:text-muted-foreground mouse:h-8 mouse:text-sm", value.length ? "min-w-12" : "min-w-32")}
          />
        </div>
        {children}
      </div>
      {error ? <p id={`${id}-error`} role="alert" className="px-4 pb-2 text-sm text-destructive duo:px-5">{error}</p> : null}
      {open ? (
        <ul id={`${id}-list`} role="listbox" aria-label="Suggestions" className="absolute inset-x-2 top-full z-20 -mt-px overflow-hidden rounded-xl bg-popover p-1 shadow-lg ring-1 ring-foreground/10 duo:inset-x-4">
          {options.map((a, i) => (
            <li
              key={a.email}
              id={`${id}-${i}`}
              role="option"
              aria-selected={i === index}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => add([a])}
              className={cn("flex min-h-12 items-center gap-3 rounded-lg px-2", i === index && "bg-accent")}
            >
              <MailAvatar kind="person" people={[a]} className="size-8 text-xs" />
              <span className="min-w-0"><span className="block truncate text-sm font-medium">{displayName(a)}</span><span className="block truncate text-xs text-muted-foreground">{a.email}</span></span>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  )
}
