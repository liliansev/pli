"use client"

import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react"
import { useQueries } from "@tanstack/react-query"
import {
  ArchiveIcon, ArrowDownIcon, ArrowLeftIcon, BellOffIcon, EllipsisVerticalIcon, FilterIcon, InboxIcon, InfoIcon, MailIcon, ReplyIcon, TagIcon, Trash2Icon,
} from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { DropdownMenu, DropdownMenuContent, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { Skeleton } from "@/components/ui/skeleton"
import { MailAvatar, hueOf } from "@/components/mail/avatar"
import { Composer, subjectOf, type ComposerHandle } from "@/components/mail/composer"
import { useMail } from "@/components/mail/context"
import { EmptyState, LoadError } from "@/components/mail/conversation-list"
import { useConversationMenu } from "@/components/mail/conversation-row"
import { FullEmail } from "@/components/mail/full-email"
import { Lining } from "@/components/mail/lining"
import { MenuItems } from "@/components/mail/menu"
import { MessageBubble, PendingBubble, type BubbleActions, type ReactionGroup } from "@/components/mail/message-bubble"
import { threadQuery, type OpenConversation } from "@/hooks/use-mailbox"
import { useTouch } from "@/hooks/use-media"
import { api } from "@/lib/api"
import type { Address, DraftSummary, Message, MessageMeta, ThreadSummary } from "@/lib/gmail/types"
import { shownIn, type Conversation, type ConversationKind } from "@/lib/mail/conversations"
import { dayLabel } from "@/lib/mail/dates"
import { displayName, stripSubjectPrefix } from "@/lib/mail/format"
import { enqueue, outbox } from "@/lib/mail/outbox"
import { replyRecipients } from "@/lib/mail/reply"
import { cn } from "@/lib/utils"

const PAGE = 6
const FLASH = [{ filter: "brightness(1)" }, { filter: "brightness(0.88)" }, { filter: "brightness(1)" }]

type Item = {
  meta: MessageMeta
  message?: Message
  day?: string
  thread?: ThreadSummary
  tail: boolean
  head: boolean
  quoted?: MessageMeta
  reactions: ReactionGroup[]
}

/** Ma réaction s'affiche avant que Gmail l'ait enregistrée, sans doublon une fois qu'elle revient. */
function withPending(reactions: ReactionGroup[], emojis: string[]) {
  const next = reactions.map((r) => ({ ...r }))
  for (const emoji of emojis) {
    const known = next.find((r) => r.emoji === emoji)
    if (!known) next.push({ emoji, names: ["Toi"], pending: true })
    else if (!known.names.includes("Toi")) known.names = [...known.names, "Toi"]
  }
  return next
}

/** Range tous les messages des sujets affichés dans un seul fil, du plus ancien au plus récent. */
function buildTimeline(threads: ThreadSummary[], bodies: Map<string, Message>, viewId: string, mine: Set<string>): Item[] {
  const metas = threads.flatMap((t) => t.messages.filter(shownIn(viewId))).sort((a, b) => a.date - b.date)
  const byRfc = new Map<string, MessageMeta>()
  for (const m of metas) {
    const full = bodies.get(m.id)
    if (full?.rfcId) byRfc.set(full.rfcId, m)
  }
  const reactions = new Map<string, ReactionGroup[]>()
  const visible = metas.filter((m) => {
    const full = bodies.get(m.id)
    const target = full?.reaction ? byRfc.get(full.inReplyTo) : undefined
    if (!full?.reaction || !target) return true
    const list = reactions.get(target.id) ?? []
    const known = list.find((r) => r.emoji === full.reaction)
    const name = mine.has(m.from.email) ? "Toi" : displayName(m.from)
    if (known) known.names.push(name)
    else list.push({ emoji: full.reaction, names: [name] })
    reactions.set(target.id, list)
    return false
  })
  const byThread = new Map(threads.map((t) => [t.id, t]))
  const lastOf = new Map<string, string>()
  return visible.map((meta, i): Item => {
    const previous = visible[i - 1]
    const next = visible[i + 1]
    const message = bodies.get(meta.id)
    const day = dayLabel(meta.date)
    const newDay = !previous || dayLabel(previous.date) !== day
    const newThread = previous?.threadId !== meta.threadId
    // On ne rappelle le message visé que si la réponse saute par-dessus d'autres.
    const target = message?.inReplyTo ? byRfc.get(message.inReplyTo) : undefined
    const quoted = target && !bodies.get(target.id)?.reaction && lastOf.get(meta.threadId) !== target.id ? target : undefined
    lastOf.set(meta.threadId, meta.id)
    const joins = (other?: MessageMeta) =>
      other && other.from.email === meta.from.email && other.threadId === meta.threadId &&
      Math.abs(other.date - meta.date) < 10 * 60_000 && dayLabel(other.date) === day
    return {
      meta, message, quoted,
      day: newDay ? day : undefined,
      thread: newThread ? byThread.get(meta.threadId) : undefined,
      head: !joins(previous),
      tail: !joins(next),
      reactions: reactions.get(meta.id) ?? [],
    }
  })
}

type Props = OpenConversation & {
  conversationKey: string
  kind: ConversationKind
  title: string
  people: Address[]
  /** Message à montrer en premier, quand on vient d'une recherche. */
  aim?: string
  onInfo: () => void
  infoOpen: boolean
}

export function ChatPane({ aim, conversationKey, conversation, kind, title, people, isLoading, error, retry, hasOlder, loadingOlder, loadOlder, onInfo, infoOpen }: Props) {
  const { mine, view, close, actions, isMobile, dismiss, draftOf } = useMail()
  const [depth, setDepth] = useState(PAGE)
  const [viewing, setViewing] = useState<Message | null>(null)
  const [away, setAway] = useState(false)
  const [writing, setWriting] = useState(false)
  const [dropping, setDropping] = useState(false)
  const composer = useRef<ComposerHandle>(null)
  const elsewhere = view === "TRASH" || view === "SPAM"
  const shownView = elsewhere ? view : "ALL"

  const threads = useMemo(() => {
    const every = conversation?.threads ?? []
    const at = aim ? every.findIndex((t) => t.messages.some((m) => m.id === aim)) : -1
    return every.slice(-Math.max(depth, at < 0 ? 0 : every.length - at))
  }, [conversation, depth, aim])
  const hidden = (conversation?.threads.length ?? 0) - threads.length

  const bodies = useQueries({
    queries: threads.map((t) => threadQuery(t.id)),
    combine: useCallback(
      (results: { data?: { messages: Message[] }; isError: boolean; refetch: () => unknown }[]) => ({
        map: new Map(results.flatMap((r) => r.data?.messages.map((m) => [m.id, m] as const) ?? [])),
        failed: results.filter((r) => r.isError),
      }),
      [],
    ),
  })

  const items = useMemo(() => buildTimeline(threads, bodies.map, shownView, mine), [threads, bodies.map, shownView, mine])
  const all = outbox.use()
  const pending = useMemo(() => all.filter((p) => p.conversationKey === conversationKey), [all, conversationKey])
  const outgoing = pending.filter((p) => !p.input.reaction)
  const reactionsOnTheWay = pending.filter((p) => p.input.reaction)

  /* --- Lu, et repère des nouveaux messages --- */

  const [firstUnread, setFirstUnread] = useState<string | null | undefined>(undefined)
  const unreadIds = items.filter((i) => i.meta.labelIds.includes("UNREAD") && !mine.has(i.meta.from.email)).map((i) => i.meta.id)
  if (firstUnread === undefined && items.length) setFirstUnread(unreadIds[0] ?? null)
  const unread = conversation?.unread ?? 0
  const latest = useRef(conversation)
  latest.current = conversation
  useEffect(() => {
    if (!unread || elsewhere) return
    const read = () => {
      if (document.visibilityState === "visible" && latest.current) actions.markRead(latest.current.threads)
    }
    read()
    document.addEventListener("visibilitychange", read)
    return () => document.removeEventListener("visibilitychange", read)
  }, [unread, elsewhere, actions])

  /* --- Défilement --- */

  const scroller = useRef<HTMLDivElement>(null)
  const content = useRef<HTMLDivElement>(null)
  /** Où rester calé pendant que les corps des messages se chargent. */
  const pin = useRef<"aim" | "start" | "bottom" | "free" | number>(aim ? "aim" : "start")

  const settle = useCallback(() => {
    const box = scroller.current
    if (!box) return
    if (pin.current === "aim") {
      const found = box.querySelector<HTMLElement>(`[data-message="${aim}"]`)
      if (!found) return
      const { top, height } = found.getBoundingClientRect()
      box.scrollTop += top - box.getBoundingClientRect().top - Math.max(72, (box.clientHeight - height) / 2)
    } else if (pin.current === "bottom") box.scrollTop = box.scrollHeight
    else if (pin.current === "start") {
      const mark = box.querySelector<HTMLElement>("[data-new]")
      box.scrollTop = mark ? mark.offsetTop - 72 : box.scrollHeight
    } else if (typeof pin.current === "number") box.scrollTop = box.scrollHeight - pin.current
  }, [aim])

  useLayoutEffect(settle, [items, outgoing.length, settle])
  useEffect(() => {
    if (!content.current || !scroller.current) return
    let planned = 0
    const observer = new ResizeObserver(() => {
      cancelAnimationFrame(planned)
      planned = requestAnimationFrame(settle)
    })
    observer.observe(content.current)
    observer.observe(scroller.current)
    return () => {
      cancelAnimationFrame(planned)
      observer.disconnect()
    }
  }, [settle])

  // Le message trouvé clignote une fois : on sait tout de suite lequel c'est.
  const ready = Boolean(aim) && items.some((i) => i.meta.id === aim && i.message)
  useEffect(() => {
    if (ready) content.current?.querySelector(`[data-message="${aim}"]`)?.animate(FLASH, { duration: 1100, delay: 200 })
  }, [ready, aim])

  const onScroll = () => {
    const box = scroller.current
    if (!box) return
    setAway(box.scrollHeight - box.scrollTop - box.clientHeight > 400)
  }
  /** Dès qu'on touche au défilement, c'est la personne qui décide. */
  const release = () => {
    requestAnimationFrame(() => {
      const box = scroller.current
      if (box) pin.current = box.scrollHeight - box.scrollTop - box.clientHeight < 80 ? "bottom" : "free"
    })
  }
  const toBottom = useCallback(() => {
    pin.current = "bottom"
    scroller.current?.scrollTo({ top: scroller.current.scrollHeight, behavior: "smooth" })
  }, [])

  const showOlder = () => {
    const box = scroller.current
    if (box) pin.current = box.scrollHeight - box.scrollTop
    if (hidden > 0) setDepth(depth + PAGE)
    else {
      setDepth(depth + PAGE)
      loadOlder()
    }
  }

  /* --- Actions sur les messages --- */

  const on = useMemo<BubbleActions>(
    () => ({
      reply(message, everyone) {
        setWriting(true)
        requestAnimationFrame(() => composer.current?.reply(message, everyone))
      },
      react(message, emoji) {
        enqueue(conversationKey, { ...replyRecipients(message, mine), replyToId: message.id, reaction: emoji })
      },
      view: setViewing,
      jump(id) {
        const element = scroller.current?.querySelector<HTMLElement>(`[data-message="${id}"]`)
        if (!element) return
        pin.current = "free"
        element.scrollIntoView({ block: "center", behavior: "smooth" })
        element.animate(FLASH, { duration: 900, delay: 250 })
      },
    }),
    [conversationKey, mine],
  )

  const subtitle =
    kind === "group" ? `${people.length + 1} participants` : kind === "self" ? "Les messages que tu t'envoies" : people[0]?.email
  const draft = draftOf(conversationKey, conversation?.threads)
  const canWrite = !elsewhere && (kind !== "channel" || writing)

  return (
    <section
      aria-label={`Discussion avec ${title}`}
      className="relative flex h-full min-w-0 flex-1 flex-col bg-chat"
      onDragOver={(e) => {
        if (!canWrite || !e.dataTransfer.types.includes("Files")) return
        e.preventDefault()
        setDropping(true)
      }}
      onDragLeave={(e) => !e.currentTarget.contains(e.relatedTarget as Node | null) && setDropping(false)}
      onDrop={(e) => {
        if (!dropping) return
        e.preventDefault()
        setDropping(false)
        composer.current?.addFiles(e.dataTransfer.files)
      }}
    >
      <Lining seed={conversationKey} />

      {/* Couché, clavier ouvert, il reste à peine la hauteur du champ : on voit ce qu'on écrit, pas l'en-tête. */}
      <header className="relative z-10 shrink-0 border-b bg-background pt-safe flat:in-data-keyboard:hidden">
        <div className="flex h-16 items-center gap-1 pr-[calc(0.5rem+env(safe-area-inset-right))] pl-[calc(0.25rem+env(safe-area-inset-left))] flat:h-13 duo:pl-4">
          <Button variant="ghost" size="icon-touch" aria-label="Revenir à la liste" className="duo:hidden" onClick={close}><ArrowLeftIcon /></Button>
          <h2 className="min-w-0 flex-1">
          <button type="button" onClick={onInfo} aria-expanded={infoOpen} className="flex min-h-12 w-full min-w-0 items-center gap-3 rounded-xl pr-2 text-left">
            <MailAvatar kind={kind} people={people} className="size-10 text-sm" />
            <span className="min-w-0">
              <span className="block truncate leading-5 font-semibold">{title}</span>
              <span className="block truncate text-sm leading-5 text-muted-foreground">{subtitle}</span>
            </span>
          </button>
          </h2>
          {conversation ? <HeaderActions conversation={conversation} onInfo={onInfo} /> : null}
        </div>
      </header>

      <div
        ref={scroller}
        onScroll={onScroll}
        onWheel={release}
        onTouchMove={release}
        onPointerUp={release}
        onKeyDown={release}
        tabIndex={-1}
        className="relative min-h-0 flex-1 overflow-x-hidden overflow-y-auto overscroll-contain"
      >
        <div ref={content} className="mx-auto flex min-h-full max-w-5xl flex-col justify-end edge-2 pt-3 pb-3 duo:edge-6">
          {error && !items.length ? (
            <div className="my-auto rounded-2xl bg-background"><LoadError message={error.message} onRetry={retry} /></div>
          ) : isLoading && !items.length ? (
            <ChatSkeleton />
          ) : (
            <>
              {hidden > 0 || hasOlder ? (
                <Button variant="outline" size="touch" className="mx-auto my-2 rounded-full bg-background dark:bg-background" onClick={showOlder} disabled={loadingOlder}>
                  {loadingOlder ? "Chargement…" : "Voir les échanges plus anciens"}
                </Button>
              ) : null}
              {items.length === 0 && !outgoing.length ? (
                <div className="m-auto max-w-xs rounded-2xl bg-background px-5 py-4 text-center text-sm shadow-bubble">
                  <p className="font-semibold">{kind === "self" ? "Ton bloc-notes" : "Premier message"}</p>
                  <p className="mt-1 text-pretty text-muted-foreground">
                    {kind === "self" ? "Envoie-toi un lien, une idée ou un fichier : il arrivera dans ta boîte." : `Écris à ${title} : le message partira par e-mail.`}
                  </p>
                </div>
              ) : null}
              {items.map((item) => {
                const fromMe = mine.has(item.meta.from.email)
                const waiting = reactionsOnTheWay.filter((p) => p.input.replyToId === item.meta.id)
                return (
                  <div key={item.meta.id} className={cn(item.head ? "mt-2.5" : "mt-0.5")}>
                    {item.day ? <p className="mx-auto my-3 w-fit rounded-full bg-bubble px-3 py-1 text-xs font-medium text-muted-foreground shadow-bubble first-letter:uppercase">{item.day}</p> : null}
                    {item.meta.id === firstUnread ? (
                      <p data-new className="my-3 flex items-center gap-3 text-sm font-semibold before:h-px before:flex-1 before:bg-primary/40 after:h-px after:flex-1 after:bg-primary/40">
                        <span className="rounded-full bg-signal px-3 py-0.5 text-signal-foreground">Nouveau</span>
                      </p>
                    ) : null}
                    {item.thread ? <TopicMark thread={item.thread} onReply={canWrite ? () => composer.current?.topic(item.meta.threadId) : undefined} /> : null}
                    <MessageBubble
                      meta={item.meta}
                      message={item.message}
                      fromMe={fromMe}
                      tail={item.tail}
                      author={kind === "group" && !fromMe && item.head ? displayName(item.meta.from) : undefined}
                      hue={hueOf(item.meta.from.email)}
                      quoted={item.quoted}
                      reactions={waiting.length ? withPending(item.reactions, waiting.map((p) => p.input.reaction ?? "")) : item.reactions}
                      group={kind === "group"}
                      on={on}
                    />
                  </div>
                )
              })}
              {outgoing.map((p) => (
                <div key={p.id} className="mt-2.5"><PendingBubble pending={p} onRecall={(back) => { setWriting(true); requestAnimationFrame(() => composer.current?.restore(back)) }} /></div>
              ))}
              {bodies.failed.length ? (
                <div role="alert" className="mx-auto mt-3 flex items-center gap-2 rounded-full bg-background pl-4 text-sm shadow-bubble">
                  Certains messages ne se chargent pas.
                  <Button variant="ghost" className="h-11 rounded-full font-semibold mouse:h-9" onClick={() => bodies.failed.forEach((r) => void r.refetch())}>Réessayer</Button>
                </div>
              ) : null}
            </>
          )}
        </div>
      </div>

      <div className="relative z-20">
        <Button
          variant="outline"
          size="icon"
          aria-label="Aller au dernier message"
          onClick={toBottom}
          className={cn("absolute right-[calc(1rem+env(safe-area-inset-right))] -top-14 size-11 rounded-full bg-background shadow-md transition-[opacity,transform] duration-200 dark:bg-background", away ? "" : "pointer-events-none translate-y-2 opacity-0")}
          tabIndex={away ? 0 : -1}
        >
          <ArrowDownIcon className="size-5" />
        </Button>
      </div>

      {canWrite && draft ? <DraftBar draft={draft} /> : null}
      {elsewhere ? (
        conversation ? <ElsewhereBar conversation={conversation} /> : null
      ) : canWrite ? (
        <Composer ref={composer} conversation={conversation} conversationKey={conversationKey} people={people} bodies={bodies.map} onSent={toBottom} />
      ) : (
        <ChannelBar
          bodies={bodies.map}
          conversation={conversation}
          onReply={() => setWriting(true)}
          onArchive={conversation && conversation.labelIds.includes("INBOX") ? () => dismiss(conversation, "archive") : undefined}
        />
      )}

      {dropping ? (
        <div aria-hidden className="pointer-events-none absolute inset-2 z-30 flex items-center justify-center rounded-2xl border-2 border-dashed border-primary bg-background/95 text-lg font-semibold">Dépose tes fichiers pour les joindre</div>
      ) : null}
      <FullEmail message={viewing} onClose={() => setViewing(null)} onReply={canWrite || kind === "channel" ? (m) => on.reply(m, true) : undefined} />
    </section>
  )
}

/** Un brouillon commencé ici ou dans Gmail attend sa suite, sans qu'on aille le chercher dans son dossier. */
function DraftBar({ draft }: { draft: DraftSummary }) {
  const { compose } = useMail()
  const [busy, setBusy] = useState(false)
  const resume = async () => {
    setBusy(true)
    try {
      compose({ draft: await api.draft(draft.id) })
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Ce brouillon ne s'ouvre pas.")
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="relative z-10 shrink-0 border-t bg-background edge-2 pt-1.5 duo:edge-4">
      <div className="mx-auto flex max-w-[62rem] items-center gap-2 rounded-xl bg-muted pl-3.5">
        <p className="min-w-0 flex-1 truncate text-sm"><span className="font-semibold text-destructive">Brouillon : </span>{draft.message.snippet || stripSubjectPrefix(draft.message.subject) || "vide"}</p>
        <Button variant="ghost" className="h-11 rounded-xl px-3.5 font-semibold hover:bg-secondary mouse:h-10" disabled={busy} onClick={() => void resume()}>{busy ? "Ouverture…" : "Reprendre"}</Button>
      </div>
    </div>
  )
}

function HeaderActions({ conversation, onInfo }: { conversation: Conversation; onInfo: () => void }) {
  const { close, dismiss, openLabels, view } = useMail()
  const groups = useConversationMenu(conversation, { afterUnread: close })
  const inbox = conversation.labelIds.includes("INBOX") && view !== "TRASH" && view !== "SPAM"
  return (
    <>
      {inbox ? (
        <Button variant="ghost" size="icon-touch" aria-label="Archiver" title="Archiver (E)" onClick={() => dismiss(conversation, "archive")}><ArchiveIcon /></Button>
      ) : null}
      <Button variant="ghost" size="icon-touch" aria-label="Libellés" title="Libellés (L)" className="hidden lg:inline-flex" onClick={() => openLabels(conversation.threads)}><TagIcon /></Button>
      <DropdownMenu modal={false}>
        <DropdownMenuTrigger asChild>
          <Button variant="ghost" size="icon-touch" aria-label="Autres actions"><EllipsisVerticalIcon /></Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end">
          <MenuItems kind="dropdown" groups={[[{ label: "Infos, sujets et fichiers", icon: InfoIcon, onSelect: onInfo }], ...groups]} />
        </DropdownMenuContent>
      </DropdownMenu>
    </>
  )
}

/** Repère de sujet : l'objet de l'e-mail, posé dans la discussion comme une étiquette. */
function TopicMark({ thread, onReply }: { thread: ThreadSummary; onReply?: () => void }) {
  const { actions, openLabels, view } = useMail()
  const inbox = thread.messages.some((m) => m.labelIds.includes("INBOX"))
  const elsewhere = view === "TRASH" || view === "SPAM"
  return (
    <div className="my-2 flex justify-center">
      <DropdownMenu modal={false}>
        <DropdownMenuTrigger asChild>
          <Button variant="ghost" className="relative h-auto min-h-8 max-w-[90%] gap-2 rounded-lg bg-bubble px-3 py-1 text-[0.8125rem] font-semibold shadow-bubble before:absolute before:-inset-y-1.75 before:inset-x-0 dark:hover:bg-accent">
            <MailIcon aria-hidden className="size-3.5 text-muted-foreground" />
            <span className="truncate">{subjectOf(thread)}</span>
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="center">
          <MenuItems
            kind="dropdown"
            groups={
              elsewhere
                ? [[{ label: "Remettre dans Discussions", icon: InboxIcon, onSelect: () => (view === "SPAM" ? actions.notSpam([thread]) : void actions.untrash([thread])) }]]
                : [
                    [
                      onReply && { label: "Écrire dans ce sujet", icon: ReplyIcon, onSelect: onReply },
                      { label: "Libellés du sujet…", icon: TagIcon, onSelect: () => openLabels([thread]) },
                      inbox
                        ? { label: "Archiver ce sujet", icon: ArchiveIcon, onSelect: () => actions.archive([thread]) }
                        : { label: "Remettre dans Discussions", icon: InboxIcon, onSelect: () => actions.unarchive([thread]) },
                    ],
                    [{ label: "Mettre ce sujet à la corbeille", icon: Trash2Icon, destructive: true, onSelect: () => void actions.trash([thread]) }],
                  ]
            }
          />
        </DropdownMenuContent>
      </DropdownMenu>
    </div>
  )
}

const BAR = "relative z-10 flex shrink-0 flex-wrap items-center justify-center gap-2 border-t bg-background edge-3 pt-2.5 pb-[calc(env(safe-area-inset-bottom)+0.625rem)] flat:pt-1.5 flat:pb-[max(0.375rem,env(safe-area-inset-bottom))]"

function ElsewhereBar({ conversation }: { conversation: Conversation }) {
  const { view, actions, close, confirm } = useMail()
  const spam = view === "SPAM"
  return (
    <div className={BAR}>
      <Button size="touch" onClick={() => { close(); if (spam) actions.notSpam(conversation.threads); else void actions.untrash(conversation.threads) }}>
        {spam ? "Ce n'est pas un spam" : "Restaurer"}
      </Button>
      <Button
        variant="destructive"
        size="touch"
        onClick={() =>
          confirm({
            title: "Supprimer définitivement ?",
            description: `Les messages de « ${conversation.title} » dans ce dossier seront effacés de Gmail. Impossible de revenir en arrière.`,
            action: "Supprimer définitivement",
            onConfirm: () => { close(); void actions.destroy(conversation.threads) },
          })
        }
      >
        Supprimer définitivement
      </Button>
    </div>
  )
}

/** Bouton réduit à son icône quand la colonne est étroite. */
const SHORT = "@max-[38.5rem]:w-11 @max-[38.5rem]:rounded-full @max-[38.5rem]:px-0 mouse:@max-[38.5rem]:w-9"

/** Une newsletter ne se lit pas comme une conversation : on propose les gestes utiles à la place du clavier. */
function ChannelBar({ bodies, conversation, onReply, onArchive }: {
  bodies: Map<string, Message>; conversation?: Conversation; onReply: () => void; onArchive?: () => void
}) {
  const { confirm, openSettings } = useMail()
  const sender = conversation?.people[0]
  const unsubscribe = [...bodies.values()].filter((m) => m.unsubscribe && m.from.email === sender?.email).sort((a, b) => b.date - a.date)[0]?.unsubscribe
  const leave = () => {
    if (!unsubscribe) return
    const { url, mailto } = unsubscribe
    if (url) {
      confirm({
        title: `Se désabonner de ${sender ? displayName(sender) : "ce canal"} ?`,
        description: `La page de désabonnement de l'expéditeur va s'ouvrir (${new URL(url).hostname}).`,
        action: "Ouvrir la page",
        safe: true,
        onConfirm: () => window.open(url, "_blank", "noopener,noreferrer"),
      })
    } else if (mailto) {
      const { pathname, searchParams } = new URL(mailto)
      confirm({
        title: `Se désabonner de ${sender ? displayName(sender) : "ce canal"} ?`,
        description: `Un e-mail de désabonnement partira à ${decodeURIComponent(pathname)}.`,
        action: "Envoyer la demande",
        safe: true,
        onConfirm: () =>
          void api
            .send({ to: [{ name: "", email: decodeURIComponent(pathname) }], subject: searchParams.get("subject") ?? "unsubscribe", text: searchParams.get("body") ?? "unsubscribe" })
            .then(() => toast("Demande de désabonnement envoyée"))
            .catch((e: unknown) => toast.error(e instanceof Error ? e.message : "La demande n'est pas partie.")),
      })
    }
  }
  return (
    // La place dépend de la colonne, pas de l'écran : le panneau d'infos peut la réduire.
    <div className="@container relative z-10 shrink-0">
    <div className={BAR}>
      {onArchive ? <Button variant="outline" size="touch" className="hidden @[38.5rem]:inline-flex" onClick={onArchive}><ArchiveIcon aria-hidden /> Archiver</Button> : null}
      {unsubscribe ? <Button variant="outline" size="touch" onClick={leave}><BellOffIcon aria-hidden /> Se désabonner</Button> : null}
      {sender ? (
        <Button variant="outline" size="touch" className={SHORT} aria-label="Créer une règle pour cet expéditeur" onClick={() => openSettings({ tab: "filters", filterFrom: sender.email })}>
          <FilterIcon aria-hidden /> <span className="hidden @[38.5rem]:inline">Créer une règle</span>
        </Button>
      ) : null}
      <Button variant="ghost" size="touch" className={SHORT} aria-label="Répondre" onClick={onReply}><ReplyIcon aria-hidden /> <span className="hidden @[38.5rem]:inline">Répondre</span></Button>
    </div>
    </div>
  )
}

function ChatSkeleton() {
  return (
    <div role="status" aria-label="Chargement des messages" className="flex flex-col gap-3 pb-2">
      {["w-64 h-16", "w-48 h-11 self-end", "w-72 h-24", "w-56 h-14 self-end"].map((shape) => <Skeleton key={shape} className={cn("rounded-[1.125rem] bg-background", shape)} />)}
    </div>
  )
}

export function NoConversation() {
  const touch = useTouch()
  return (
    <div className="relative hidden flex-1 items-center justify-center bg-chat duo:flex">
      <Lining seed="pli" />
      <div className="relative rounded-3xl bg-background">
        <EmptyState seed="pli" title="Ouvre une discussion" text={touch ? "Choisis quelqu'un dans la liste pour lire vos échanges." : "Flèches haut et bas pour passer d'une discussion à l'autre, N pour écrire, / pour chercher, ? pour tout voir."} />
      </div>
    </div>
  )
}
