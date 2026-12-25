"use client"

import { Fragment } from "react"
import {
  ArchiveIcon, FileTextIcon, MessagesSquareIcon, PencilLineIcon, PlusIcon, SendIcon, SettingsIcon, ShieldAlertIcon, StarIcon, TagIcon, Trash2Icon,
  type LucideIcon,
} from "lucide-react"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Tooltip, TooltipContent, TooltipTrigger } from "@/components/ui/tooltip"
import { useMail } from "@/components/mail/context"
import { useDraftCount } from "@/hooks/use-mailbox"
import { SITE_NAME } from "@/lib/site"
import type { Label } from "@/lib/gmail/types"
import { labelColor, labelPlace } from "@/lib/mail/colors"
import { SYSTEM_VIEWS, type SystemView } from "@/lib/mail/conversations"
import { cn } from "@/lib/utils"

const plural = (count: number, word: string) => (count > 1 ? `${word}s` : word)
export const unreadCount = (count: number) => (count > 1 ? "non lus" : "non lu")

const ICONS: Record<SystemView, LucideIcon> = {
  INBOX: MessagesSquareIcon, STARRED: StarIcon, SENT: SendIcon, DRAFT: FileTextIcon, ARCHIVE: ArchiveIcon, SPAM: ShieldAlertIcon, TRASH: Trash2Icon,
}

export function LabelDot({ label, className }: { label: Label; className?: string }) {
  return (
    <span
      aria-hidden
      className={cn("size-3 shrink-0 rounded-[4px] ring-1 ring-black/10", className)}
      style={{ background: labelColor(label).backgroundColor }}
    />
  )
}

/** « À lire » donne « Lir » : le premier mot qui porte du sens, en trois lettres. */
function shortName(name: string) {
  const last = (name.split("/").at(-1) ?? name).trim()
  const word = last.split(/[\s'’-]+/).find((w) => w.length > 2) ?? last
  return word.charAt(0).toUpperCase() + word.slice(1, 3).toLowerCase()
}

/** Encre ou blanc, selon ce qui se lit le mieux sur la couleur du libellé. */
function readableOn(hex: string) {
  const [r, g, b] = [1, 3, 5].map((i) => {
    const c = parseInt(hex.slice(i, i + 2), 16) / 255
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  })
  const luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
  return luminance > 0.18 ? "#0b1020" : "#ffffff"
}

/** Dans la colonne étroite, une pastille de couleur ne suffit pas à reconnaître un libellé. */
function LabelInitial({ label }: { label: Label }) {
  const { backgroundColor } = labelColor(label)
  return (
    <span
      aria-hidden
      className="hidden h-6 w-9 shrink-0 items-center justify-center rounded-md text-xs font-bold duo:flex xl:hidden"
      style={{ background: backgroundColor, color: readableOn(backgroundColor) }}
    >
      {shortName(label.name)}
    </span>
  )
}

function useCount(id: SystemView) {
  const { labels } = useMail()
  const drafts = useDraftCount()
  if (id === "DRAFT") return drafts
  return labels.find((l) => l.id === id)?.unread ?? 0
}

function FolderIcon({ id }: { id: SystemView }) {
  const Icon = ICONS[id]
  return <Icon aria-hidden className="size-5" strokeWidth={1.8} />
}

function Row({ id, title, name = title, depth = 0, icon, count, quiet, onPick }: {
  id: string; title: string; /** Nom complet, quand le titre est abrégé. */ name?: string; depth?: number; icon: React.ReactNode; count: number; quiet?: boolean; onPick?: () => void
}) {
  const { view, setView, search } = useMail()
  // Une recherche porte sur toute la boîte : aucun dossier n'est alors « le bon ».
  const active = view === id && !search
  return (
    <Tooltip>
      <TooltipTrigger asChild>
        <Button
          variant="ghost"
          aria-current={active ? "page" : undefined}
          title={name === title ? undefined : name}
          onClick={() => {
            setView(id)
            onPick?.()
          }}
          className={cn(
            "relative h-11 w-full justify-start gap-3 rounded-xl px-3 text-base font-medium mouse:h-10 duo:justify-center duo:text-sm xl:justify-start",
            "duo:text-sidebar-foreground duo:hover:bg-sidebar-accent/45 duo:hover:text-sidebar-accent-foreground duo:dark:hover:bg-sidebar-accent/45",
            active && "bg-accent font-semibold duo:bg-sidebar-accent duo:text-sidebar-accent-foreground duo:hover:bg-sidebar-accent duo:dark:hover:bg-sidebar-accent",
          )}
        >
          <span className="flex size-5 shrink-0 items-center justify-center solo:ml-(--indent) xl:ml-(--indent)" style={{ "--indent": `${Math.min(depth, 3)}rem` } as React.CSSProperties}>{icon}</span>
          <span className="min-w-0 flex-1 truncate text-left duo:sr-only xl:not-sr-only xl:min-w-0 xl:flex-1 xl:truncate">{title}</span>
          {count ? (
            <span
              className={cn(
                "text-sm tabular-nums xl:text-xs",
                // Colonne étroite : une pastille posée sur le coin, cerclée du fond pour ne rien brouiller.
                "duo:max-xl:absolute duo:max-xl:-top-0.5 duo:max-xl:-right-1 duo:max-xl:flex duo:max-xl:h-4.5 duo:max-xl:min-w-4.5 duo:max-xl:items-center duo:max-xl:justify-center duo:max-xl:rounded-full duo:max-xl:px-1 duo:max-xl:text-[0.6875rem] duo:max-xl:font-bold duo:max-xl:ring-2 duo:max-xl:ring-sidebar",
                quiet
                  ? "solo:opacity-75 xl:opacity-75 duo:max-xl:bg-sidebar-foreground duo:max-xl:text-sidebar"
                  : "font-bold duo:max-xl:bg-sidebar-primary duo:max-xl:text-sidebar-primary-foreground xl:text-sidebar-primary",
              )}
            >
              <span className="sr-only">{"\u00a0: "}</span><span className="duo:max-xl:hidden">{count}</span><span aria-hidden className="hidden duo:max-xl:inline">{count > 99 ? "99+" : count}</span><span className="sr-only"> {id === "DRAFT" ? plural(count, "brouillon") : unreadCount(count)}</span>
            </span>
          ) : null}
        </Button>
      </TooltipTrigger>
      <TooltipContent side="right" className="hidden duo:block xl:hidden">{name}</TooltipContent>
    </Tooltip>
  )
}

function SystemRow({ id, onPick }: { id: SystemView; onPick?: () => void }) {
  return <Row id={id} title={SYSTEM_VIEWS[id].title} icon={<FolderIcon id={id} />} count={useCount(id)} quiet={id !== "INBOX"} onPick={onPick} />
}

/** Dossiers et libellés, dans la colonne de gauche ou dans le tiroir du téléphone. */
export function Folders({ onPick }: { onPick?: () => void }) {
  const { labels, openSettings } = useMail()
  const own = labels.filter((l) => l.type === "user")
  return (
    <>
      <ul className="flex flex-col gap-0.5">
        {(Object.keys(SYSTEM_VIEWS) as SystemView[]).map((id) => <li key={id}><SystemRow id={id} onPick={onPick} /></li>)}
      </ul>
      <div className="mt-5 flex items-center justify-between pl-3 duo:justify-center duo:pl-0 xl:justify-between xl:pl-3">
        <h2 className="text-sm font-medium text-muted-foreground duo:sr-only xl:not-sr-only xl:text-xs xl:text-sidebar-foreground/75">Libellés</h2>
        <Button
          variant="ghost"
          size="icon-touch"
          aria-label="Gérer les libellés"
          onClick={() => {
            onPick?.()
            openSettings({ tab: "labels" })
          }}
          className="mouse:size-8 duo:text-sidebar-foreground duo:hover:bg-sidebar-accent duo:hover:text-sidebar-accent-foreground duo:dark:hover:bg-sidebar-accent [&_svg:not([class*='size-'])]:size-4"
        >
          <PlusIcon />
        </Button>
      </div>
      {own.length ? (
        <ul className="flex flex-col gap-0.5">
          {own.map((label) => (
            <li key={label.id}>
              <Row id={label.id} {...labelPlace(label, own)} name={label.name} icon={<><LabelDot label={label} className="duo:hidden xl:block" /><LabelInitial label={label} /></>} count={label.unread ?? 0} quiet onPick={onPick} />
            </li>
          ))}
        </ul>
      ) : (
        <p className="flex items-center gap-2 px-3 py-2 text-sm text-muted-foreground duo:hidden xl:flex xl:text-sidebar-foreground/75">
          <TagIcon aria-hidden className="size-4 shrink-0" /> Range tes échanges par projet ou par client.
        </p>
      )}
    </>
  )
}

export function Sidebar() {
  const { compose, openSettings, me } = useMail()
  return (
    <aside className="hidden w-18 shrink-0 flex-col bg-sidebar pt-safe text-sidebar-foreground duo:flex xl:w-60 min-[1800px]:w-72">
      <div className="flex h-16 shrink-0 items-center justify-center px-3 xl:justify-start xl:px-5">
        <span className="text-xl font-bold tracking-tight text-sidebar-primary">{SITE_NAME}</span>
      </div>
      <div className="px-3 pb-3">
        <Button
          onClick={() => compose()}
          aria-label="Nouveau message"
          className="h-11 w-full rounded-xl bg-sidebar-primary font-semibold text-sidebar-primary-foreground hover:bg-sidebar-primary hover:brightness-95 duo:text-sm"
        >
          <PencilLineIcon aria-hidden className="size-4.5" />
          <span className="hidden xl:inline">Nouveau message</span>
        </Button>
      </div>
      <nav aria-label="Dossiers" className="min-h-0 flex-1 overflow-y-auto mask-b-from-[calc(100%-1.5rem)] px-3 pt-1 pb-6 scrollbar-none">
        <Folders />
      </nav>
      <div className="border-t border-sidebar-border p-3 pb-[max(0.75rem,env(safe-area-inset-bottom))]">
        <Button
          variant="ghost"
          onClick={() => openSettings()}
          aria-label={`Réglages, ${me.email}`}
          className="h-11 w-full justify-center gap-3 rounded-xl px-3 hover:bg-sidebar-accent hover:text-sidebar-accent-foreground dark:hover:bg-sidebar-accent xl:justify-start"
        >
          <SettingsIcon aria-hidden className="size-5" strokeWidth={1.8} />
          <span className="hidden min-w-0 flex-1 truncate text-left xl:inline">{me.name || me.email}</span>
        </Button>
      </div>
    </aside>
  )
}

/** Écrire est au milieu de la barre : toujours sous le pouce, et jamais posé sur la liste. */
export function MobileTabs() {
  const { view, setView, openFolders, openSettings, labels, compose } = useMail()
  const unread = labels.find((l) => l.id === "INBOX")?.unread ?? 0
  const tabs = [
    { title: "Discussions", icon: MessagesSquareIcon, active: view === "INBOX", onClick: () => setView("INBOX"), badge: unread },
    { title: "Favoris", icon: StarIcon, active: view === "STARRED", onClick: () => setView("STARRED") },
    { title: "Dossiers", icon: ArchiveIcon, active: view !== "INBOX" && view !== "STARRED", onClick: openFolders },
    { title: "Réglages", icon: SettingsIcon, active: false, onClick: () => openSettings() },
  ]
  return (
    <nav aria-label="Navigation principale" className="shrink-0 border-t bg-background pb-safe flat:min-w-0 flat:flex-1 flat:border-t-0 flat:pr-[env(safe-area-inset-right)] duo:hidden">
      <ul className="grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)_4rem_minmax(0,1fr)_minmax(0,1fr)]">
        {tabs.map(({ title, icon: Icon, active, onClick, badge }, i) => (
          <Fragment key={title}>
          {i === 2 ? (
            <li className="grid place-items-center">
              <Button aria-label="Nouveau message" onClick={() => compose()} className="h-11 w-14 rounded-2xl bg-signal text-signal-foreground hover:bg-signal/95">
                <PencilLineIcon aria-hidden className="size-5.5" />
              </Button>
            </li>
          ) : null}
          <li>
            <Button
              variant="ghost"
              onClick={onClick}
              aria-current={active ? "page" : undefined}
              className={cn("h-15 w-full flex-col gap-1 rounded-none text-xs max-[22rem]:text-[0.6875rem] flat:h-13 flat:gap-0 hover:bg-transparent dark:hover:bg-transparent", active ? "font-semibold text-foreground" : "text-muted-foreground")}
            >
              <span className={cn("relative flex h-7 w-14 flat:h-6 items-center justify-center rounded-full transition-colors", active && "bg-accent")}>
                <Icon aria-hidden className="size-5" strokeWidth={active ? 2.2 : 1.8} />
                {badge ? (
                  <Badge className="absolute -top-1 right-1 h-4.5 min-w-4.5 bg-signal px-1 text-[0.6875rem] font-bold text-signal-foreground tabular-nums ring-2 ring-background">
                    {badge > 99 ? "99+" : badge}<span className="sr-only"> {unreadCount(badge)}</span>
                  </Badge>
                ) : null}
              </span>
              {title}
            </Button>
          </li>
          </Fragment>
        ))}
      </ul>
    </nav>
  )
}
