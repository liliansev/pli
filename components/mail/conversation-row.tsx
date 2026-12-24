"use client"

import { memo, useMemo, type CSSProperties } from "react"
import {
  ArchiveIcon, ArchiveRestoreIcon, CheckIcon, CornerUpLeftIcon, InboxIcon, ListChecksIcon, MailIcon, MailOpenIcon, ShieldAlertIcon, ShieldCheckIcon, StarIcon, TagIcon, Trash2Icon,
} from "lucide-react"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { ContextMenu, ContextMenuContent, ContextMenuTrigger } from "@/components/ui/context-menu"
import { MailAvatar } from "@/components/mail/avatar"
import { useMail } from "@/components/mail/context"
import { MenuItems, type MenuGroups } from "@/components/mail/menu"
import { Marked } from "@/components/mail/marked"
import { LabelDot, unreadCount } from "@/components/mail/sidebar"
import { useFoundMessage } from "@/hooks/use-mailbox"
import { useSwipe } from "@/hooks/use-swipe"
import type { Conversation } from "@/lib/mail/conversations"
import { readBody } from "@/lib/mail/body"
import { fullDate, listDate } from "@/lib/mail/dates"
import { excerptAround, hasWord, searchWords } from "@/lib/mail/excerpt"
import { displayName, stripSubjectPrefix } from "@/lib/mail/format"
import type { MessageMeta } from "@/lib/gmail/types"
import { cn } from "@/lib/utils"

/** Actions d'une discussion, identiques dans la liste et dans l'en-tête. */
export function useConversationMenu(conversation: Conversation, extra?: { select?: () => void; afterUnread?: () => void }): MenuGroups {
  const { actions, mine, view, openLabels, scope, dismiss, confirm } = useMail()
  const { threads, unread } = conversation
  const archived = !conversation.labelIds.includes("INBOX")
  if (view === "TRASH" || view === "SPAM") {
    return [
      [
        view === "TRASH"
          ? { label: "Restaurer", icon: ArchiveRestoreIcon, onSelect: () => void actions.untrash(threads) }
          : { label: "Ce n'est pas un spam", icon: ShieldCheckIcon, onSelect: () => actions.notSpam(threads) },
        extra?.select && { label: "Sélectionner", icon: ListChecksIcon, onSelect: extra.select },
      ],
      [{
        label: "Supprimer définitivement", icon: Trash2Icon, destructive: true,
        onSelect: () => confirm({
          title: "Supprimer définitivement ?",
          description: `Les messages de « ${conversation.title} » dans ce dossier seront effacés de Gmail. Impossible de revenir en arrière.`,
          action: "Supprimer définitivement",
          onConfirm: () => void actions.destroy(threads),
        }),
      }],
    ]
  }
  return [
    [
      archived
        ? { label: "Remettre dans Discussions", icon: InboxIcon, onSelect: () => actions.unarchive(threads) }
        : { label: "Archiver", icon: ArchiveIcon, onSelect: () => dismiss(conversation, "archive") },
      unread
        ? { label: "Marquer comme lu", icon: MailOpenIcon, onSelect: () => actions.markRead(threads) }
        : { label: "Marquer comme non lu", icon: MailIcon, onSelect: () => { extra?.afterUnread?.(); actions.markUnread(threads, mine) } },
      { label: "Libellés…", icon: TagIcon, onSelect: () => openLabels(scope(conversation)) },
      extra?.select && { label: "Sélectionner", icon: ListChecksIcon, onSelect: extra.select },
    ],
    [
      { label: "Signaler comme spam", icon: ShieldAlertIcon, onSelect: () => dismiss(conversation, "spam") },
      { label: "Mettre à la corbeille", icon: Trash2Icon, destructive: true, onSelect: () => dismiss(conversation, "trash") },
    ],
  ]
}

type Props = {
  conversation: Conversation
  active: boolean
  selecting: boolean
  selected: boolean
  draft?: string
  onOpen: (key: string) => void
  onSelect: (key: string) => void
}

/** Le passage trouvé. L'aperçu de Gmail ne donne que le début du message : au besoin, on lit la suite. */
function Found({ hit, words }: { hit: MessageMeta; words: string[] }) {
  const inSnippet = !words.length || hasWord(hit.snippet, words)
  const message = useFoundMessage(hit.id, !inSnippet && !hasWord(hit.subject, words) && !hasWord(`${hit.from.name} ${hit.from.email}`, words))
  const excerpt = useMemo(() => {
    if (inSnippet) return excerptAround(hit.snippet, words) ?? hit.snippet
    if (!message) return hit.snippet
    const body = readBody(message)
    return excerptAround(body.kind === "text" ? body.plain : message.text, words) ?? hit.snippet
  }, [inSnippet, hit.snippet, message, words])
  return <Marked text={excerpt || "Message sans texte"} words={words} />
}

export const ConversationRow = memo(function ConversationRow({ conversation, active, selecting, selected, draft, onOpen, onSelect }: Props) {
  const { actions, mine, labels, view, search, draftOf, dismiss } = useMail()
  const { key, hit, unread, threads } = conversation
  const last = hit ?? conversation.last
  const subject = hit ? stripSubjectPrefix(hit.subject) || "Sans objet" : conversation.subject
  const words = useMemo(() => (hit ? searchWords(search) : []), [hit, search])
  const saved = hit || ["TRASH", "SPAM", "SENT"].includes(view) ? undefined : draftOf(key, threads)?.message
  // Un brouillon plus vieux que le dernier message, ou une nouveauté à lire, ne masque pas l'essentiel.
  const unfinished = draft ?? (saved && !unread && saved.date > last.date ? saved.snippet || "vide" : undefined)
  const groups = useConversationMenu(conversation, { select: () => onSelect(key) })
  const fromMe = mine.has(last.from.email)
  const own = labels.filter((l) => l.type === "user" && conversation.labelIds.includes(l.id)).slice(0, 3)
  const reacted = fromMe ? last.snippet.match(/^.{1,60}? (a réagi .+)$/)?.[1].replace(/^a /, "Tu as ") : undefined
  const elsewhere = view === "TRASH" || view === "SPAM"
  const archived = !conversation.labelIds.includes("INBOX")

  const swipe = useSwipe<HTMLButtonElement>(
    selecting
      ? {}
      : {
          left: () => {
            if (view === "TRASH") void actions.untrash(threads)
            else if (view === "SPAM") actions.notSpam(threads)
            else if (archived) actions.unarchive(threads)
            else dismiss(conversation, "archive")
          },
          right: elsewhere ? undefined : () => (unread ? actions.markRead(threads) : actions.markUnread(threads, mine)),
        },
  )
  const canArchive = !selecting && !elsewhere && !archived
  const LeftIcon = elsewhere || archived ? InboxIcon : ArchiveIcon

  return (
    <ContextMenu>
      <div className="group/swipe relative overflow-hidden">
        <div
          aria-hidden
          className="absolute inset-0 hidden items-center justify-between bg-secondary px-7 text-secondary-foreground transition-colors duration-150 group-data-[swipe=left]/swipe:flex group-data-[swipe=right]/swipe:flex group-data-[armed=true]/swipe:bg-primary group-data-[armed=true]/swipe:text-primary-foreground"
        >
          {unread ? <MailOpenIcon className="size-5.5" /> : <MailIcon className="size-5.5" />}
          <LeftIcon className="size-5.5" />
        </div>
        <ContextMenuTrigger asChild>
          <button
            type="button"
            ref={swipe.ref}
            {...swipe.handlers}
            data-row={key}
            aria-current={active ? "true" : undefined}
            aria-pressed={selecting ? selected : undefined}
            onClick={() => (selecting ? onSelect(key) : onOpen(key))}
            style={{ "--row": active ? "var(--accent)" : "var(--background)" } as CSSProperties}
            className={cn(
              "relative flex h-21 w-full touch-pan-y items-center gap-3 bg-(--row) edge-3 text-left transition-colors select-none [-webkit-touch-callout:none] hover:bg-muted focus-visible:-outline-offset-2 data-[state=open]:bg-accent",
              selected && "bg-accent",
            )}
          >
            <span className="relative">
              <MailAvatar kind={conversation.kind} people={conversation.people} />
              {selected ? (
                <span className="absolute inset-0 flex items-center justify-center rounded-full bg-primary text-primary-foreground">
                  <CheckIcon className="size-6" aria-hidden />
                </span>
              ) : null}
            </span>
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="flex items-baseline gap-2">
                <span className={cn("min-w-0 flex-1 truncate text-[0.9375rem] leading-6", unread ? "font-bold" : "font-medium")}><Marked text={conversation.title} words={words} /></span>
                <time
                  dateTime={new Date(last.date).toISOString()}
                  title={fullDate(last.date)}
                  className={cn("shrink-0 text-xs tabular-nums", unread ? "font-semibold text-foreground" : "text-muted-foreground")}
                >
                  {listDate(last.date)}
                </time>
              </span>
              <span className={cn("truncate text-sm leading-5", unread ? "font-semibold" : "text-foreground/85")}><Marked text={subject} words={words} /></span>
              <span className={cn("flex items-center gap-1.5", canArchive && "pointer-fine:group-hover/swipe:pr-10")}>
                <span className="min-w-0 flex-1 truncate text-sm leading-5 text-muted-foreground">
                  {unfinished ? (
                    <><span className="font-medium text-destructive">Brouillon : </span>{unfinished}</>
                  ) : (
                    <>
                      {fromMe && !reacted ? <CornerUpLeftIcon aria-label="Toi :" className="mr-1 inline size-3.5 align-[-2px]" /> : null}
                      {conversation.kind === "group" && !fromMe ? `${displayName(last.from).split(" ")[0]} : ` : null}
                      {hit ? <Found hit={hit} words={words} /> : (reacted ?? (last.snippet || "Message sans texte"))}
                    </>
                  )}
                </span>
                <span className={cn("flex shrink-0 items-center gap-1.5", canArchive && "pointer-fine:group-hover/swipe:hidden")}>
                {own.map((label) => <LabelDot key={label.id} label={label} className="size-2.5" />)}
                {own.length ? <span className="sr-only">Libellés : {own.map((l) => l.name).join(", ")}</span> : null}
                {conversation.starred ? <StarIcon aria-label="Favori" className="size-3.5 shrink-0 fill-star text-star" /> : null}
                {unread ? (
                  <Badge className="h-5 min-w-5 shrink-0 bg-signal px-1.5 text-xs font-bold text-signal-foreground tabular-nums">
                    {unread}<span className="sr-only"> {unreadCount(unread)}</span>
                  </Badge>
                ) : null}
                </span>
              </span>
            </span>
          </button>
        </ContextMenuTrigger>
        {canArchive ? (
          <Button
            variant="outline"
            size="icon"
            tabIndex={-1}
            aria-label={`Archiver ${conversation.title}`}
            title="Archiver"
            onClick={() => dismiss(conversation, "archive")}
            className="absolute right-3 bottom-2 hidden rounded-full bg-background pointer-fine:group-hover/swipe:inline-flex dark:bg-background dark:hover:bg-secondary"
          >
            <ArchiveIcon aria-hidden />
          </Button>
        ) : null}
      </div>
      <ContextMenuContent>
        <MenuItems groups={groups} kind="context" />
      </ContextMenuContent>
    </ContextMenu>
  )
})

