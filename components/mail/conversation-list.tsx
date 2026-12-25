"use client"

import { useEffect, useRef, useState, type RefObject } from "react"
import {
  ArchiveIcon, BookmarkPlusIcon, CheckCheckIcon, CheckIcon, EllipsisVerticalIcon, KeyboardIcon, ListChecksIcon, MailOpenIcon, PencilIcon, RefreshCwIcon, SearchIcon, TagIcon, Trash2Icon, XIcon,
} from "lucide-react"
import { toast } from "sonner"
import { useQueryClient } from "@tanstack/react-query"
import { Button } from "@/components/ui/button"
import { DropdownMenu, DropdownMenuContent, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { InputGroup, InputGroupAddon, InputGroupButton, InputGroupInput } from "@/components/ui/input-group"
import { useMail } from "@/components/mail/context"
import { AwayStrip } from "@/components/mail/away-strip"
import { ConversationRow } from "@/components/mail/conversation-row"
import { FilterBar } from "@/components/mail/filters"
import { OpenEnvelope } from "@/components/mail/lining"
import { MenuItems } from "@/components/mail/menu"
import { DENSITIES, ROW_HEIGHT, ROW_PLACE, RowContent } from "@/components/mail/row-content"
import { ListSkeleton, RowSkeleton } from "@/components/mail/skeletons"
import { useDrafts } from "@/hooks/use-mailbox"
import { api } from "@/lib/api"
import { viewTitle, type Conversation } from "@/lib/mail/conversations"
import { isEmpty, sameCriteria } from "@/lib/mail/criteria"
import { listDate } from "@/lib/mail/dates"
import { displayName } from "@/lib/mail/format"
import { preferences, unsent } from "@/lib/store"
import type { Criteria } from "@/lib/validations/views"
import { useTouch } from "@/hooks/use-media"
import { cn } from "@/lib/utils"

/** Recherches toutes prêtes : elles montrent aussi la syntaxe de Gmail. */
const SEARCHES = [
  { title: "Pièce jointe", q: "has:attachment" },
  { title: "Non lus", q: "is:unread" },
  { title: "7 jours", q: "newer_than:7d" },
  { title: "Envoyés par moi", q: "from:me" },
  { title: "Gros fichiers", q: "larger:5M" },
]

const EMPTY: Record<string, { title: string; text: string }> = {
  INBOX: { title: "Tout est trié", text: "Les nouveaux messages arriveront ici. Ce que tu as archivé reste dans Archives." },
  STARRED: { title: "Aucun favori", text: "Ajoute une étoile à un message pour le retrouver ici." },
  SENT: { title: "Rien d'envoyé", text: "Tes messages envoyés s'afficheront ici." },
  DRAFT: { title: "Aucun brouillon", text: "Un message commencé puis fermé est gardé ici." },
  ARCHIVE: { title: "Archives vides", text: "Archive une discussion pour la ranger ici. Elle revient dans Discussions si on te répond." },
  SPAM: { title: "Pas de spam", text: "Gmail efface les spams après 30 jours." },
  TRASH: { title: "Corbeille vide", text: "Gmail efface son contenu après 30 jours." },
}

export function EmptyState({ title, text, seed, plain, children }: { title: string; text: string; seed?: string; /** Sans dessin, quand un autre est déjà à l'écran. */ plain?: boolean; children?: React.ReactNode }) {
  return (
    <div className="flex flex-col items-center px-8 py-14 text-center">
      {plain ? null : <OpenEnvelope seed={seed ?? title} className="mb-6 w-32" />}
      <p className="font-semibold">{title}</p>
      <p className="mt-1 max-w-[32ch] text-sm text-pretty text-muted-foreground">{text}</p>
      {children}
    </div>
  )
}

export function LoadError({ message, onRetry }: { message: string; onRetry: () => void }) {
  return (
    <div role="alert" className="flex flex-col items-center gap-4 px-8 py-14 text-center">
      <p className="max-w-[36ch] text-sm text-pretty">{message}</p>
      <Button variant="outline" size="touch" onClick={onRetry}>Réessayer</Button>
    </div>
  )
}

/** Pages lues d'affilée avant de demander s'il faut continuer : les critères que Gmail ignore obligent à tout lire. */
const STRETCH = 6

type Props = {
  conversations: Conversation[]
  criteria: Criteria
  onCriteria: (criteria: Criteria | null) => void
  /** Première réponse tirée de ce qui est déjà chargé : la vraie arrive. */
  waiting: boolean
  /** Pages déjà lues quand il faut lire les discussions pour les filtrer, sinon 0. */
  slowPages: number
  status: "pending" | "error" | "success"
  error: Error | null
  hasMore: boolean
  loadingMore: boolean
  loadMore: () => void
  retry: () => void
  searchText: string
  onSearch: (text: string) => void
  searchRef: RefObject<HTMLInputElement | null>
  /** Ordre affiché, pour la navigation au clavier et le passage à la suite. */
  onOrder: (keys: string[]) => void
}

export function ConversationList({ conversations: shown, criteria, onCriteria, waiting, slowPages, status, error, hasMore, loadingMore, loadMore, retry, searchText, onSearch, searchRef, onOrder }: Props) {
  const { actions, view, place, saved, openView, labels, open, openKey, search, openLabels, openShortcuts, confirm, me } = useMail()
  const touch = useTouch()
  const client = useQueryClient()
  const texts = unsent.use()
  const { density } = preferences.use()
  const [selection, setSelection] = useState<Set<string> | null>(null)
  const [focused, setFocused] = useState(false)
  const [previousPlace, setPreviousPlace] = useState(place)
  if (previousPlace !== place) {
    setPreviousPlace(place)
    setSelection(null)
  }

  const isDrafts = view === "DRAFT" && !search
  const elsewhere = view === "TRASH" || view === "SPAM"
  const filtered = !isEmpty(criteria)
  /** Jusqu'où lire sans redemander, quand presque rien ne passe le filtre. */
  const [reach, setReach] = useState({ place, pages: STRETCH })
  const limit = reach.place === place ? reach.pages : STRETCH
  const paused = hasMore && !waiting && slowPages >= limit && shown.length < slowPages * 3
  useEffect(() => onOrder(shown.map((c) => c.key)), [shown, onOrder])

  const sentinel = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const element = sentinel.current
    if (!element || !hasMore || loadingMore || paused) return
    const observer = new IntersectionObserver(([entry]) => entry.isIntersecting && loadMore(), { rootMargin: "400px" })
    observer.observe(element)
    return () => observer.disconnect()
  }, [hasMore, loadingMore, loadMore, paused, shown.length])

  const toggle = (key: string) =>
    setSelection((current) => {
      const next = new Set(current)
      if (!next.delete(key)) next.add(key)
      return next.size ? next : null
    })

  const picked = selection ? shown.filter((c) => selection.has(c.key)).flatMap((c) => c.threads) : []
  const unreadThreads = shown.filter((c) => c.unread).flatMap((c) => c.threads)
  const title = search ? "Recherche" : (saved?.name ?? viewTitle(view, labels))
  const count = `${shown.length}${hasMore || waiting ? "+" : ""}`
  const found = !shown.length ? (hasMore || waiting ? "Recherche en cours…" : "Aucune discussion") : `Voir ${shown.length > 1 ? `les ${count} discussions` : hasMore ? "les discussions" : "1 discussion"}`
  const modified = Boolean(saved && !search && !sameCriteria(criteria, saved.criteria))

  const emptyFolder = () =>
    confirm({
      title: view === "TRASH" ? "Vider la corbeille ?" : "Supprimer tous les spams ?",
      description: "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.",
      action: view === "TRASH" ? "Vider la corbeille" : "Supprimer les spams",
      onConfirm: () => {
        const run = async () => {
          // On relit la première page tant qu'il en reste : supprimer décale la pagination.
          for (let i = 0; i < 50; i++) {
            const { threads } = await api.threads({ label: view, max: 100 })
            if (!threads.length) break
            await api.act({ ids: threads.map((t) => t.id), action: "delete" })
          }
        }
        toast.promise(run().finally(() => client.invalidateQueries({ queryKey: ["threads"] })), {
          loading: "Suppression en cours…",
          success: "Dossier vidé",
          error: (e) => (e instanceof Error ? e.message : "La suppression n'a pas abouti."),
        })
      },
    })

  const groups = [
    [
      saved && !search && { label: "Modifier la vue", icon: PencilIcon, onSelect: () => openView({ ...saved, criteria }) },
      !saved && filtered && !search && { label: "Créer une vue", icon: BookmarkPlusIcon, onSelect: () => openView({ scope: view, criteria }) },
    ],
    [
      unreadThreads.length > 0 && { label: "Tout marquer comme lu", icon: CheckCheckIcon, onSelect: () => actions.markRead(unreadThreads) },
      shown.length > 0 && !isDrafts && { label: "Sélectionner", icon: ListChecksIcon, onSelect: () => setSelection(new Set()) },
      { label: "Actualiser", icon: RefreshCwIcon, onSelect: () => void client.invalidateQueries({ queryKey: isDrafts ? ["drafts"] : ["threads"] }) },
      !touch && { label: "Raccourcis clavier", icon: KeyboardIcon, onSelect: openShortcuts },
    ],
    DENSITIES.map(({ id, title: name, icon }) => ({
      label: `Affichage ${name.toLowerCase()}`, icon: density === id ? CheckIcon : icon, current: density === id,
      onSelect: () => preferences.set((p) => ({ ...p, density: id })),
    })),
    [
      elsewhere && !search && !filtered && shown.length > 0 && {
        label: view === "TRASH" ? "Vider la corbeille" : "Supprimer tous les spams", icon: Trash2Icon, destructive: true, onSelect: emptyFolder,
      },
    ],
  ]

  return (
    <section aria-label={title} className="@container relative flex h-full min-h-0 w-full flex-col bg-background pt-safe">
      <div className="shrink-0 flat:flex flat:h-14 flat:items-center flat:gap-3 flat:pr-[calc(0.5rem+env(safe-area-inset-right))] flat:pl-[calc(1rem+env(safe-area-inset-left))]">
      {selection ? (
        <div className="flex h-16 shrink-0 items-center gap-1 bg-accent px-2 flat:h-12 flat:min-w-80 flat:rounded-xl flat:px-0.5">
          <Button variant="ghost" size="icon-touch" aria-label="Quitter la sélection" onClick={() => setSelection(null)}><XIcon /></Button>
          <p aria-live="polite" className="min-w-0 flex-1 truncate font-semibold">
            {/* Le chiffre d'abord : dans une colonne étroite, le mot ne tient pas à côté des boutons. */}
            {selection.size ? <>{selection.size}<span className="sr-only @[25rem]:not-sr-only"> sélectionnée{selection.size > 1 ? "s" : ""}</span></> : "Choisis des discussions"}
          </p>
          {(!selection.size ? [] : elsewhere
            ? [{ label: "Restaurer", icon: ArchiveIcon, run: () => (view === "SPAM" ? actions.notSpam(picked) : void actions.untrash(picked)) }]
            : [
                { label: "Marquer comme lu", icon: MailOpenIcon, run: () => actions.markRead(picked) },
                { label: "Libellés", icon: TagIcon, run: () => openLabels(picked) },
                { label: "Archiver", icon: ArchiveIcon, run: () => actions.archive(picked) },
                { label: "Mettre à la corbeille", icon: Trash2Icon, run: () => void actions.trash(picked) },
              ]
          ).map(({ label, icon: Icon, run }) => (
            <Button
              key={label}
              variant="ghost"
              size="icon-touch"
              aria-label={label}
              title={label}
              onClick={() => {
                run()
                setSelection(null)
              }}
            >
              <Icon />
            </Button>
          ))}
        </div>
      ) : (
        <header className="flex h-16 shrink-0 items-center gap-1 pr-2 pl-4 flat:contents">
          <h1 className="min-w-0 flex-1 truncate text-[1.375rem] font-bold tracking-tight flat:max-w-48 flat:flex-none">{title}{modified ? <span className="text-sm font-normal tracking-normal text-muted-foreground"> · modifiée</span> : null}</h1>
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild>
              <Button variant="ghost" size="icon-touch" aria-label="Autres actions" className="flat:order-last"><EllipsisVerticalIcon /></Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end"><MenuItems groups={groups} kind="dropdown" /></DropdownMenuContent>
          </DropdownMenu>
        </header>
      )}

      <search className="shrink-0 px-3 flat:min-w-36 flat:flex-1 flat:px-0">
        <InputGroup className="h-11 rounded-full border-transparent bg-muted mouse:h-10">
          <InputGroupAddon className="pl-3.5"><SearchIcon aria-hidden /></InputGroupAddon>
          <InputGroupInput
            ref={searchRef}
            type="search"
            enterKeyHint="search"
            aria-label="Rechercher dans tous les messages"
            placeholder="Rechercher"
            value={searchText}
            onChange={(e) => onSearch(e.target.value)}
            onFocus={() => setFocused(true)}
            onBlur={() => setFocused(false)}
            onKeyDown={(e) => {
              if (e.key !== "Escape") return
              onSearch("")
              e.currentTarget.blur()
            }}
            className="h-full [&::-webkit-search-cancel-button]:hidden"
          />
          {searchText ? (
            <InputGroupAddon align="inline-end" className="pr-2">
              <InputGroupButton size="icon-sm" aria-label="Effacer la recherche" className="relative rounded-full before:absolute before:-inset-1.75" onClick={() => onSearch("")}><XIcon /></InputGroupButton>
            </InputGroupAddon>
          ) : null}
        </InputGroup>
      </search>

      <div className={cn("scrollbar-none flex h-13 shrink-0 empty:h-3 items-center overflow-x-auto pl-3 flat:h-11 flat:min-w-0 flat:shrink flat:pl-0 flat:empty:hidden [mask-image:linear-gradient(to_right,black_calc(100%-1.25rem),transparent)]", selection && "flat:hidden")}>
        {focused && !searchText ? (
          <div role="group" aria-label="Recherches rapides" className="flex gap-1.5">
            {SEARCHES.filter(({ q }) => !me.demo || !q.startsWith("larger")).map(({ title: name, q }) => (
              <Button key={q} variant="outline" className="relative h-9 rounded-full px-3.5 before:absolute before:-inset-y-[5px] before:inset-x-0 mouse:h-8" onMouseDown={(e) => e.preventDefault()} onClick={() => onSearch(q)}>{name}</Button>
            ))}
          </div>
        ) : isDrafts ? null : (
          <FilterBar criteria={criteria} onChange={onCriteria} found={found} none={!shown.length} />
        )}
        {isDrafts && !focused ? null : <span aria-hidden className="w-5 shrink-0" />}
      </div>
      </div>

      {place === "INBOX" && !search ? <AwayStrip /> : null}
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain pb-4">
        {isDrafts ? (
          <DraftList />
        ) : status === "pending" || (waiting && !shown.length) ? (
          <ListSkeleton />
        ) : status === "error" && !shown.length ? (
          <LoadError message={error?.message ?? "Impossible de lire ta boîte."} onRetry={retry} />
        ) : shown.length ? (
          <ul>
            {shown.map((conversation) => (
              <li key={conversation.key} className={cn("[content-visibility:auto]", ROW_PLACE[density])}>
                <ConversationRow
                  conversation={conversation}
                  density={density}
                  active={openKey === conversation.key}
                  selecting={Boolean(selection)}
                  selected={selection?.has(conversation.key) ?? false}
                  draft={texts[conversation.key]}
                  onOpen={open}
                  onSelect={toggle}
                />
              </li>
            ))}
          </ul>
        ) : hasMore ? null : search && filtered ? (
          <EmptyState plain title="Aucun résultat avec ces filtres" text="Un message correspond peut-être, mais tes filtres l'écartent.">
            <Button variant="outline" size="touch" className="mt-5" onClick={() => onCriteria({})}>Chercher sans filtre</Button>
          </EmptyState>
        ) : search ? (
          <EmptyState plain title="Aucun résultat" text="Essaie un autre mot, un nom ou une adresse. Les recherches de Gmail marchent aussi, comme from:marie." />
        ) : saved ? (
          <EmptyState title="Rien dans cette vue" text="Dès qu'une discussion répond à ses critères, elle apparaît ici.">
            <Button variant="outline" size="touch" className="mt-5" onClick={() => openView({ ...saved, criteria })}>Modifier la vue</Button>
          </EmptyState>
        ) : filtered ? (
          <EmptyState title="Rien avec ces filtres" text="Retires-en un, ou affiche tout.">
            <Button variant="outline" size="touch" className="mt-5" onClick={() => onCriteria({})}>Tout afficher</Button>
          </EmptyState>
        ) : (
          <EmptyState {...(EMPTY[view] ?? { title: "Aucune discussion ici", text: "Ajoute ce libellé à une discussion pour la retrouver ici." })} />
        )}
        {paused ? (
          <div className="flex flex-col items-center gap-3 px-8 py-6 text-center">
            <p className="max-w-[36ch] text-sm text-pretty text-muted-foreground">{shown.length ? "Rien d'autre" : "Rien"} dans les {slowPages * 25} derniers échanges.</p>
            <Button variant="outline" size="touch" onClick={() => { setReach({ place, pages: slowPages + STRETCH }); loadMore() }}>Chercher plus loin</Button>
          </div>
        ) : hasMore ? (
          <div ref={sentinel} role="status" aria-label="Chargement de la suite" ><RowSkeleton density={density} /></div>
        ) : null}
      </div>
    </section>
  )
}

function DraftList() {
  const { compose, me } = useMail()
  const drafts = useDrafts()
  const { density } = preferences.use()
  const [opening, setOpening] = useState("")
  const openDraft = async (id: string) => {
    setOpening(id)
    try {
      compose({ draft: await api.draft(id) })
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Ce brouillon ne s'ouvre pas.")
      void drafts.refetch()
    } finally {
      setOpening("")
    }
  }
  if (drafts.isPending) return <ListSkeleton />
  if (drafts.isError && !drafts.drafts.length) return <LoadError message={drafts.error.message} onRetry={() => void drafts.refetch()} />
  if (!drafts.drafts.length && !drafts.hasNextPage) return <EmptyState {...EMPTY.DRAFT} />
  return (
    <>
    <ul>
      {drafts.drafts.map((draft) => {
        const { to, cc, subject, snippet, date } = draft.message
        const people = [...to, ...cc]
        return (
          <li key={draft.id}>
            <button
              type="button"
              aria-busy={opening === draft.id}
              disabled={Boolean(opening)}
              onClick={() => void openDraft(draft.id)}
              className={cn("flex w-full items-center gap-3 edge-3 text-left transition-colors hover:bg-muted focus-visible:-outline-offset-2 aria-busy:animate-pulse aria-busy:bg-muted", ROW_HEIGHT[density], density === "zen" && "gap-2")}
            >
              <RowContent
                density={density}
                kind={people.length > 1 ? "group" : "person"}
                people={people.length ? people : [{ name: me.name, email: me.email }]}
                name={people.map(displayName).join(", ") || "Sans destinataire"}
                date={<time className="shrink-0 text-xs text-muted-foreground tabular-nums">{listDate(date)}</time>}
                subject={subject || "Sans objet"}
                preview={<><span className="font-medium text-destructive">Brouillon : </span>{snippet || "vide"}</>}
              />
            </button>
          </li>
        )
      })}
    </ul>
    {drafts.hasNextPage ? (
      <div className="flex justify-center py-3">
        <Button variant="outline" size="touch" disabled={drafts.isFetchingNextPage} onClick={() => void drafts.fetchNextPage()}>
          {drafts.isFetchingNextPage ? "Chargement…" : "Voir les brouillons plus anciens"}
        </Button>
      </div>
    ) : null}
    </>
  )
}
