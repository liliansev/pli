"use client"

import { memo, useMemo, type CSSProperties } from "react"
import {
  CheckIcon, ChevronDownIcon, ClockIcon, CopyIcon, EllipsisIcon, ForwardIcon, MailIcon, MailOpenIcon, ReplyIcon, StarIcon, Trash2Icon, TriangleAlertIcon, UndoIcon, UserIcon,
} from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { ContextMenu, ContextMenuContent, ContextMenuItem, ContextMenuSeparator, ContextMenuTrigger } from "@/components/ui/context-menu"
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { Skeleton } from "@/components/ui/skeleton"
import { FileRow, Pictures, isPicture } from "@/components/mail/attachments"
import { useMail } from "@/components/mail/context"
import { EmailFrame } from "@/components/mail/email-frame"
import { MenuItems, type MenuGroups } from "@/components/mail/menu"
import { MessageText } from "@/components/mail/message-text"
import { useSwipe } from "@/hooks/use-swipe"
import type { Message, MessageMeta } from "@/lib/gmail/types"
import { readBody } from "@/lib/mail/body"
import { fullDate, timeOf } from "@/lib/mail/dates"
import { displayName } from "@/lib/mail/format"
import { recall, retry, sendNow, type Pending } from "@/lib/mail/outbox"
import { canReact } from "@/lib/mail/reply"
import { cn } from "@/lib/utils"

const REACTIONS = ["👍", "❤️", "😂", "😮", "🙏", "🎉"]

export type ReactionGroup = { emoji: string; names: string[]; pending?: boolean }

export type BubbleActions = {
  reply: (message: Message, all: boolean) => void
  react: (message: Message, emoji: string) => void
  view: (message: Message) => void
  jump: (id: string) => void
}

type Props = {
  meta: MessageMeta
  message?: Message
  fromMe: boolean
  /** Dernière bulle d'une suite du même auteur : elle porte la pointe. */
  tail: boolean
  /** Première bulle d'une suite, dans un groupe : elle porte le nom. */
  author?: string
  hue?: number
  quoted?: MessageMeta
  reactions: ReactionGroup[]
  group: boolean
  on: BubbleActions
}

const shape = (fromMe: boolean, tail: boolean) =>
  cn(
    "relative rounded-[1.125rem] shadow-bubble",
    fromMe ? "bg-mine text-mine-foreground" : "bg-bubble text-bubble-foreground",
    tail && (fromMe ? "rounded-br-[0.3rem]" : "rounded-bl-[0.3rem]"),
  )

function ReactionBar({ onPick, Item }: { onPick: (emoji: string) => void; Item: typeof DropdownMenuItem | typeof ContextMenuItem }) {
  return (
    <div role="group" aria-label="Réagir" className="flex justify-between gap-0.5 p-0.5">
      {REACTIONS.map((emoji) => (
        <Item key={emoji} aria-label={`Réagir avec ${emoji}`} onSelect={() => onPick(emoji)} className="size-11 shrink-0 justify-center rounded-full p-0! text-2xl mouse:size-9 mouse:text-xl">{emoji}</Item>
      ))}
    </div>
  )
}

export const MessageBubble = memo(function MessageBubble({ meta, message, fromMe, tail, author, hue, quoted, reactions, group, on }: Props) {
  const { actions, compose, view, close } = useMail()
  const body = useMemo(() => message && readBody(message), [message])
  const starred = meta.labelIds.includes("STARRED")
  const trashed = view === "TRASH"
  const swipe = useSwipe<HTMLDivElement>({ threshold: 64, right: message ? () => on.reply(message, true) : undefined })

  const pictures = message?.attachments.filter((f) => !f.inline && isPicture(f)) ?? []
  // Une image « en ligne » d'un simple message texte n'apparaît nulle part ailleurs : on la montre.
  const inlinePictures = body?.kind === "text" ? (message?.attachments.filter((f) => f.inline && isPicture(f) && f.size > 12_000) ?? []) : []
  const files = message?.attachments.filter((f) => !f.inline && !isPicture(f)) ?? []
  const rich = body?.kind === "rich"
  const emojiOnly = body?.kind === "text" && body.emojiOnly && !message?.attachments.length && !quoted
  const empty = body?.kind === "text" && !body.plain

  const groups: MenuGroups = message
    ? [
        [
          !trashed && { label: group ? "Répondre à tous" : "Répondre", icon: ReplyIcon, onSelect: () => on.reply(message, true) },
          !trashed && group && !fromMe && { label: "Répondre en privé", icon: UserIcon, onSelect: () => on.reply(message, false) },
          { label: "Transférer", icon: ForwardIcon, onSelect: () => compose({ forward: message }) },
          {
            label: "Copier le texte", icon: CopyIcon,
            onSelect: () =>
              void navigator.clipboard
                .writeText(body?.kind === "text" ? body.plain : message.text)
                .then(() => toast("Texte copié"))
                .catch(() => toast.error("Ton navigateur bloque la copie.")),
          },
        ],
        [
          { label: starred ? "Retirer des favoris" : "Ajouter aux favoris", icon: StarIcon, onSelect: () => void actions.star(meta.id, !starred) },
          !fromMe && !trashed && {
            label: "Marquer comme non lu", icon: MailIcon,
            onSelect: () => {
              close()
              void actions.change({ messageIds: [meta.id], add: ["UNREAD"] })
            },
          },
          { label: "Voir l'e-mail complet", icon: MailOpenIcon, onSelect: () => on.view(message) },
        ],
        [
          trashed
            ? { label: "Restaurer ce message", icon: UndoIcon, onSelect: () => void actions.trashMessage(meta.id, true) }
            : { label: "Mettre à la corbeille", icon: Trash2Icon, destructive: true, onSelect: () => void actions.trashMessage(meta.id) },
        ],
      ]
    : []
  const reactable = message && canReact(message) && !trashed

  return (
    <ContextMenu>
      <div className={cn("group/bubble relative flex items-end gap-1", fromMe ? "justify-end" : "justify-start", reactions.length && "mb-5")}>
        <ReplyIcon aria-hidden className="absolute top-1/2 left-1 size-5 -translate-y-1/2 text-primary opacity-0 transition-opacity group-data-[armed=true]/bubble:opacity-100" />
        <ContextMenuTrigger asChild disabled={!message}>
          <div
            ref={swipe.ref}
            {...swipe.handlers}
            data-message={meta.id}
            className={cn(
              "max-w-[86%] min-w-0 touch-pan-y [-webkit-touch-callout:none] duo:max-w-[min(80%,38rem)]",
              rich ? "w-full duo:w-160 duo:max-w-[92%]" : pictures.length || inlinePictures.length ? "w-88 duo:max-w-88" : "",
              emojiOnly ? "relative" : shape(fromMe, tail),
            )}
          >
            {author ? <p className="tint-text px-3 pt-1.5 text-sm font-semibold" style={{ "--hue": hue } as CSSProperties}>{author}</p> : null}
            {quoted ? (
              <button
                type="button"
                onClick={() => on.jump(quoted.id)}
                className="mx-1.5 mt-1.5 flex w-[calc(100%-0.75rem)] min-w-40 flex-col rounded-xl bg-current/8 px-3 py-1.5 text-left text-sm transition-colors hover:bg-current/12"
              >
                <span className="font-semibold">{displayName(quoted.from)}</span>
                <span className="line-clamp-2 opacity-80">{quoted.snippet}</span>
              </button>
            ) : null}

            {!message || !body ? (
              <div className="px-3 pt-2" aria-busy="true">
                <p className="line-clamp-3 text-[0.9375rem] leading-[1.45] wrap-anywhere">{meta.snippet}</p>
                <Skeleton className="mt-2 h-3 w-32 bg-current/10" />
              </div>
            ) : (
              <>
                {pictures.length || inlinePictures.length ? <Pictures files={[...pictures, ...inlinePictures]} className="m-1" /> : null}
                {rich ? (
                  <div className="p-1">
                    <EmailFrame message={message} />
                  </div>
                ) : body.kind === "text" && body.plain ? (
                  emojiOnly ? (
                    <p className="px-1 text-5xl leading-tight">{body.plain}</p>
                  ) : (
                    <MessageText segments={body.segments} className="px-3 pt-2 text-[0.9375rem] leading-[1.45]" />
                  )
                ) : null}
                {files.length ? <div className="flex min-w-60 flex-col gap-1 p-1">{files.map((file) => <FileRow key={file.id} file={file} />)}</div> : null}
                {empty && !message.attachments.length && !body.forwarded ? <p className="px-3 pt-2 text-[0.9375rem] italic opacity-75">Message sans texte</p> : null}
                {body.kind === "text" && body.forwarded ? (
                  <button type="button" onClick={() => on.view(message)} className="mx-1.5 mt-1.5 flex min-h-11 w-[calc(100%-0.75rem)] items-center gap-2 rounded-xl bg-current/8 px-3 text-left text-sm font-medium transition-colors hover:bg-current/12">
                    <ForwardIcon aria-hidden className="size-4 shrink-0" /> Lire le message transféré
                  </button>
                ) : null}
              </>
            )}

            <div className={cn("flex items-center justify-end gap-1 px-3 pt-0.5 pb-1.5 text-[0.6875rem] tabular-nums", emojiOnly ? "text-foreground" : fromMe ? "text-mine-muted" : "text-muted-foreground")}>
              {message && body?.kind === "text" && body.hasMore && !body.forwarded && !fromMe ? (
                <button
                  type="button"
                  aria-label="Voir l'e-mail complet"
                  title="Voir l'e-mail complet"
                  onClick={() => on.view(message)}
                  className="relative mr-auto flex h-4 items-center rounded-full bg-current/12 px-1.5 before:absolute before:-inset-3 hover:bg-current/20"
                >
                  <EllipsisIcon aria-hidden className="size-3.5" />
                </button>
              ) : null}
              {starred ? <StarIcon aria-label="Favori" className="size-3 fill-star text-star" /> : null}
              <time dateTime={new Date(meta.date).toISOString()} title={fullDate(meta.date)}>{timeOf(meta.date)}</time>
              {fromMe ? <CheckIcon aria-label="Envoyé" className="size-3.5" strokeWidth={2.5} /> : null}
            </div>

            {reactions.length ? (
              <div className={cn("absolute -bottom-4 flex gap-1", fromMe ? "right-2" : "left-2")}>
                {reactions.map(({ emoji, names, pending }) => (
                  <span
                    key={emoji}
                    title={names.join(", ")}
                    className={cn("flex h-6 items-center gap-1 rounded-full bg-background px-1.5 text-sm text-foreground shadow-bubble ring-2 ring-chat", pending && "opacity-60")}
                  >
                    <span className="sr-only">{names.join(", ")} : </span>{emoji}
                    {names.length > 1 ? <span className="text-xs tabular-nums">{names.length}</span> : null}
                  </span>
                ))}
              </div>
            ) : null}
          </div>
        </ContextMenuTrigger>

        {message ? (
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild>
              <Button
                variant="ghost"
                size="icon"
                aria-label="Actions du message"
                className={cn(
                  "mb-1 shrink-0 rounded-full bg-background/80 text-muted-foreground opacity-0 transition-opacity group-hover/bubble:opacity-100 focus-visible:opacity-100 aria-expanded:opacity-100 pointer-coarse:hidden",
                  fromMe && "order-first",
                )}
              >
                <ChevronDownIcon />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align={fromMe ? "end" : "start"}>
              {reactable ? <><ReactionBar Item={DropdownMenuItem} onPick={(emoji) => on.react(message, emoji)} /><DropdownMenuSeparator /></> : null}
              <MenuItems groups={groups} kind="dropdown" />
            </DropdownMenuContent>
          </DropdownMenu>
        ) : null}
      </div>
      {message ? (
        <ContextMenuContent>
          {reactable ? <><ReactionBar Item={ContextMenuItem} onPick={(emoji) => on.react(message, emoji)} /><ContextMenuSeparator /></> : null}
          <MenuItems groups={groups} kind="context" />
        </ContextMenuContent>
      ) : null}
    </ContextMenu>
  )
})

/** Message en partance : on peut encore l'arrêter, ou le relancer s'il n'est pas passé. */
export function PendingBubble({ pending, onRecall }: { pending: Pending; onRecall: (pending: Pending) => void }) {
  const { status, input, files, error } = pending
  const failed = status === "failed"
  return (
    <div className="flex flex-col items-end gap-1 duration-200 animate-in fade-in-0 slide-in-from-bottom-2">
      <div className={cn(shape(true, true), "max-w-[86%] duo:max-w-[min(80%,38rem)]")}>
        {input.text ? <p className="px-3 pt-2 text-[0.9375rem] leading-[1.45] wrap-anywhere whitespace-pre-wrap">{input.text}</p> : null}
        {files.length ? <p className="px-3 pt-2 text-sm font-medium">{files.map((f) => f.name).join(", ")}</p> : null}
        <div className="flex items-center justify-end gap-1 px-3 pt-0.5 pb-1.5 text-[0.6875rem] text-mine-muted tabular-nums">
          {timeOf(pending.createdAt)}
          {failed ? <TriangleAlertIcon aria-hidden className="size-3.5" /> : <ClockIcon aria-hidden className="size-3.5" />}
        </div>
      </div>
      <div role="status" className="flex items-center gap-1 rounded-full bg-background px-1 text-sm shadow-bubble">
        {failed ? (
          <>
            <span className="pl-3 text-destructive">{error}</span>
            <Button variant="ghost" className="h-11 rounded-full font-semibold mouse:h-8" onClick={() => retry(pending.id)}>Réessayer</Button>
            <Button variant="ghost" className="h-11 rounded-full mouse:h-8" onClick={() => { const back = recall(pending.id); if (back) onRecall(back) }}>Modifier</Button>
          </>
        ) : status === "waiting" ? (
          <>
            <Button
              variant="ghost"
              className="h-11 rounded-full font-semibold mouse:h-8"
              onClick={() => {
                const back = recall(pending.id)
                if (back) onRecall(back)
              }}
            >
              <UndoIcon aria-hidden /> Annuler l&apos;envoi
            </Button>
            <Button variant="ghost" className="h-11 rounded-full text-muted-foreground mouse:h-8" onClick={() => sendNow(pending.id)}>Envoyer maintenant</Button>
          </>
        ) : (
          <span className="px-3 py-1.5 text-muted-foreground">Envoi…</span>
        )}
      </div>
    </div>
  )
}
