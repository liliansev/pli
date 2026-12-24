"use client"

import { useEffect, useImperativeHandle, useRef, useState, type Ref } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { ChevronDownIcon, FileIcon, PaperclipIcon, PlusIcon, SendHorizontalIcon, SmileIcon, XIcon } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { Input } from "@/components/ui/input"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import { Textarea } from "@/components/ui/textarea"
import { useMail } from "@/components/mail/context"
import { threadQuery } from "@/hooks/use-mailbox"
import { useTouch } from "@/hooks/use-media"
import { EMOJIS } from "@/lib/emojis"
import type { Address, Message, ThreadSummary } from "@/lib/gmail/types"
import type { Conversation } from "@/lib/mail/conversations"
import { displayName, formatSize, stripSubjectPrefix } from "@/lib/mail/format"
import { enqueue, type Pending } from "@/lib/mail/outbox"
import { replyRecipients } from "@/lib/mail/reply"
import { preferences, unsent } from "@/lib/store"
import { cn } from "@/lib/utils"

export const MAX_BYTES = 25 * 1024 * 1024
export const subjectOf = (thread: ThreadSummary) => stripSubjectPrefix(thread.messages.at(-1)?.subject ?? "") || "Sans objet"

export function EmojiButton({ onPick, className }: { onPick: (emoji: string) => void; className?: string }) {
  return (
    <Popover>
      <PopoverTrigger asChild>
        <Button variant="ghost" size="icon-touch" aria-label="Ajouter un emoji" className={className}><SmileIcon /></Button>
      </PopoverTrigger>
      <PopoverContent align="end" className="grid max-h-[min(18rem,var(--radix-popover-content-available-height))] w-84 max-w-[calc(100vw-1rem)] grid-cols-[repeat(auto-fill,2.75rem)] justify-center gap-0 overflow-y-auto p-2 mouse:grid-cols-[repeat(auto-fill,2.25rem)]">
        {EMOJIS.map((emoji) => (
          <Button key={emoji} variant="ghost" aria-label={emoji} className="size-11 p-0 text-2xl mouse:size-9 mouse:text-xl" onClick={() => onPick(emoji)}>{emoji}</Button>
        ))}
      </PopoverContent>
    </Popover>
  )
}

export function FileChips({ files, onRemove }: { files: File[]; onRemove: (index: number) => void }) {
  if (!files.length) return null
  return (
    <ul className="flex flex-wrap gap-1.5">
      {files.map((file, i) => (
        <li key={`${file.name}-${i}`} className="flex max-w-full items-center gap-2 rounded-lg bg-secondary pl-2.5 text-sm text-secondary-foreground">
          <FileIcon aria-hidden className="size-4 shrink-0" />
          <span className="max-w-48 truncate">{file.name}</span>
          <span className="shrink-0 text-xs opacity-75">{formatSize(file.size)}</span>
          <Button variant="ghost" size="icon" className="size-11 mouse:size-8" aria-label={`Retirer ${file.name}`} onClick={() => onRemove(i)}><XIcon /></Button>
        </li>
      ))}
    </ul>
  )
}

/** Ajoute des fichiers en respectant la limite de Gmail. */
export function mergeFiles(current: File[], added: Iterable<File>) {
  const next = [...current, ...added]
  if (next.reduce((sum, f) => sum + f.size, 0) <= MAX_BYTES) return next
  toast.error("Gmail limite un message à 25 Mo. Partage plutôt un lien vers le fichier.")
  return current
}

export type ComposerHandle = {
  reply: (message: Message, all: boolean) => void
  topic: (threadId: string) => void
  addFiles: (files: Iterable<File>) => void
  restore: (pending: Pending) => void
}

type Props = {
  conversation?: Conversation
  /** Clé de la discussion : elle existe même avant le premier message. */
  conversationKey: string
  people: Address[]
  bodies: Map<string, Message>
  onSent: () => void
  ref: Ref<ComposerHandle>
}

export function Composer({ conversation, conversationKey, people, bodies, onSent, ref }: Props) {
  const { mine, me, quiet } = useMail()
  const client = useQueryClient()
  const { enterSends, signReplies } = preferences.use()
  const touch = useTouch()
  const text = unsent.use()[conversationKey] ?? ""
  const [topic, setTopic] = useState<string | null>(null)
  const [subject, setSubject] = useState("")
  const [target, setTarget] = useState<{ message: Message; all: boolean } | null>(null)
  const [files, setFiles] = useState<File[]>([])
  const input = useRef<HTMLTextAreaElement>(null)
  const picker = useRef<HTMLInputElement>(null)

  const threads = conversation?.threads.toReversed() ?? []
  const isNew = topic === "new" || !threads.length
  const thread = isNew ? undefined : (threads.find((t) => t.id === (target?.message.threadId ?? topic)) ?? threads[0])

  const setText = (value: string) =>
    unsent.set(({ [conversationKey]: _, ...rest }) => (value ? { ...rest, [conversationKey]: value } : rest))
  const focus = () => requestAnimationFrame(() => input.current?.focus())
  const addFiles = (added: Iterable<File>) => setFiles((current) => mergeFiles(current, added))

  useImperativeHandle(ref, () => ({
    reply(message, all) {
      setTarget({ message, all })
      setTopic(message.threadId)
      focus()
    },
    topic(threadId) {
      setTarget(null)
      setTopic(threadId)
      focus()
    },
    addFiles,
    restore({ input: sent, files: back }) {
      setText(sent.text ?? "")
      setFiles(back)
      if (!sent.replyToId) {
        setTopic("new")
        setSubject(sent.subject ?? "")
      }
      focus()
    },
  }))

  // À la souris on écrit tout de suite. Au clavier on parcourt : E, L et les flèches doivent répondre.
  // Au téléphone, le clavier cacherait la discussion.
  useEffect(() => {
    if (!quiet.current && window.matchMedia("(pointer: fine)").matches) input.current?.focus({ preventScroll: true })
  }, [quiet])

  const canSend = Boolean(text.trim() || files.length) && (!isNew || people.length > 0 || conversationKey === "self")

  async function send() {
    if (!canSend) return
    const body = text.trim()
    const base = { text: body, signature: signReplies }
    try {
      if (isNew) {
        enqueue(conversationKey, { ...base, to: people.length ? people : [{ name: me.name, email: me.email }], subject: subject.trim(), signature: true }, files)
      } else if (thread) {
        let origin: Message | undefined = target?.message
        if (!origin) {
          const last = thread.messages.filter((m) => !m.labelIds.includes("DRAFT")).at(-1)
          if (!last) return
          origin = bodies.get(last.id)
          if (!origin) {
            const full = await client.ensureQueryData(threadQuery(thread.id))
            origin = full.messages.find((m) => m.id === last.id)
          }
          if (!origin) throw new Error("Le message auquel tu réponds n'existe plus.")
        }
        enqueue(conversationKey, { ...base, ...replyRecipients(origin, mine, target?.all ?? true), replyToId: origin.id, quote: true }, files)
      }
      setText("")
      setFiles([])
      setTarget(null)
      setSubject("")
      setTopic(null)
      onSent()
      input.current?.focus()
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Le message n'a pas pu partir.")
    }
  }

  const insert = (emoji: string) => {
    const field = input.current
    const at = field?.selectionStart ?? text.length
    setText(text.slice(0, at) + emoji + text.slice(field?.selectionEnd ?? at))
    requestAnimationFrame(() => field?.setSelectionRange(at + emoji.length, at + emoji.length))
  }

  return (
    <div className="relative z-10 shrink-0 border-t bg-background edge-2 pt-1 pb-safe duo:edge-4">
      {/* Couché, le sujet et le champ partagent une ligne : la discussion garde la hauteur. */}
      <div className="mx-auto max-w-[62rem] flat:flex flat:flex-wrap flat:items-end flat:gap-x-1">
      {target ? (
        <div className="flex items-center gap-2 py-1 flat:w-full duration-150 animate-in fade-in-0 slide-in-from-bottom-1">
          <div className="min-w-0 flex-1 rounded-xl bg-muted px-3 py-1.5 text-sm">
            <p className="truncate font-semibold">
              Réponse à {mine.has(target.message.from.email) ? "ton message" : displayName(target.message.from)}
              {target.all ? "" : ", en privé"}
            </p>
            <p className="truncate text-muted-foreground">{target.message.snippet}</p>
          </div>
          <Button variant="ghost" size="icon-touch" aria-label="Annuler la réponse" onClick={() => setTarget(null)}><XIcon /></Button>
        </div>
      ) : (
        <div className={cn("flex min-h-9 items-center gap-1 flat:mb-2", isNew ? "flat:w-72" : "flat:max-w-56")}>
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild>
              <Button variant="ghost" className="h-11 max-w-full min-w-0 shrink gap-1 rounded-lg px-2 text-[0.8125rem] font-normal text-muted-foreground mouse:h-8" disabled={!threads.length}>
                <span className="shrink-0">Sujet :</span>
                <span className="truncate font-medium text-foreground">{thread ? subjectOf(thread) : "Nouveau sujet"}</span>
                <ChevronDownIcon aria-hidden className="size-3.5" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start" className="max-h-[min(20rem,var(--radix-dropdown-menu-content-available-height))] w-80 max-w-[calc(100vw-1rem)]">
              <DropdownMenuLabel>Répondre dans le sujet</DropdownMenuLabel>
              <DropdownMenuRadioGroup value={thread?.id ?? ""} onValueChange={(id) => { setTopic(id); focus() }}>
                {threads.slice(0, 20).map((t) => (
                  <DropdownMenuRadioItem key={t.id} value={t.id}><span className="truncate">{subjectOf(t)}</span></DropdownMenuRadioItem>
                ))}
              </DropdownMenuRadioGroup>
              <DropdownMenuSeparator />
              <DropdownMenuItem onSelect={() => setTopic("new")}><PlusIcon aria-hidden /> Nouveau sujet</DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
          {isNew ? (
            <Input
              autoFocus={topic === "new"}
              aria-label="Objet du nouveau sujet"
              placeholder="Objet"
              value={subject}
              onChange={(e) => setSubject(e.target.value)}
              className="h-11 min-w-0 flex-1 border-transparent bg-muted mouse:h-8"
            />
          ) : null}
        </div>
      )}

      {files.length ? <div className="py-1 flat:order-first flat:w-full"><FileChips files={files} onRemove={(i) => setFiles((c) => c.filter((_, j) => j !== i))} /></div> : null}

      <form
        className="flex items-end gap-1 pb-2 flat:min-w-0 flat:flex-1"
        onSubmit={(e) => {
          e.preventDefault()
          void send()
        }}
      >
        <input ref={picker} type="file" multiple hidden onChange={(e) => { addFiles(e.target.files ?? []); e.target.value = "" }} />
        <Button type="button" variant="ghost" size="icon-touch" aria-label="Joindre un fichier" className="mouse:size-11" onClick={() => picker.current?.click()}><PaperclipIcon /></Button>
        <div className="relative min-w-0 flex-1">
          <Textarea
            ref={input}
            rows={1}
            value={text}
            aria-label="Écrire un message"
            placeholder="Message"
            onChange={(e) => setText(e.target.value)}
            onPaste={(e) => {
              if (!e.clipboardData.files.length) return
              e.preventDefault()
              addFiles(e.clipboardData.files)
            }}
            onKeyDown={(e) => {
              if (e.key !== "Enter" || e.nativeEvent.isComposing) return
              const force = e.metaKey || e.ctrlKey
              if (!force && (e.shiftKey || !enterSends || touch)) return
              e.preventDefault()
              void send()
            }}
            className="max-h-44 min-h-11 resize-none flat:max-h-23 rounded-[1.375rem] border-transparent bg-muted py-2.5 pr-12 pl-4 text-base leading-6 focus-visible:border-input focus-visible:ring-0 mouse:text-[0.9375rem]"
          />
          <EmojiButton onPick={insert} className="absolute right-0 bottom-0 text-muted-foreground mouse:right-1 mouse:bottom-1" />
        </div>
        <Button
          type="submit"
          aria-label="Envoyer"
          disabled={!canSend}
          className="size-11 rounded-full bg-signal p-0 text-signal-foreground hover:bg-signal hover:brightness-95 disabled:bg-muted disabled:text-muted-foreground disabled:opacity-100"
        >
          <SendHorizontalIcon className="size-5" />
        </Button>
      </form>
      </div>
    </div>
  )
}

