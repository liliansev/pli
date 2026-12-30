"use client"

import { useCallback, useEffect, useMemo, useRef, useState } from "react"
import dynamic from "next/dynamic"
import { useSearchParams } from "next/navigation"
import { useQueryClient } from "@tanstack/react-query"
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog"
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet"
import { ChatPane, NoConversation } from "@/components/mail/chat-pane"
import { ComposeDialog, type ComposeState } from "@/components/mail/compose-dialog"
import { MailContext, type ConfirmRequest, type MailContextValue, type SettingsRequest } from "@/components/mail/context"
import { ConversationList, LoadError } from "@/components/mail/conversation-list"
import { DemoStrip } from "@/components/mail/demo-strip"
import { InfoPanel } from "@/components/mail/info-panel"
import { LabelDialog } from "@/components/mail/label-dialog"
import { ShortcutsDialog } from "@/components/mail/shortcuts-dialog"
import { MobileMenu, MobileTabs, Sidebar } from "@/components/mail/sidebar"
import { AppSkeleton } from "@/components/mail/skeletons"
import { ViewDialog, type ViewDraft } from "@/components/mail/view-dialog"
import { Welcome } from "@/components/mail/welcome"
import { useDebounced } from "@/hooks/use-debounced"
import { fromKey, keys, upsertThreads, useDraftsByConversation, useLabels, useMailActions, useMe, useOpenConversation, useSearchHits, useThreads } from "@/hooks/use-mailbox"
import { SOLO, useIsMobile, useMedia } from "@/hooks/use-media"
import { useSync } from "@/hooks/use-sync"
import { useViews } from "@/hooks/use-views"
import { useVisibleHeight } from "@/hooks/use-visible-height"
import { ApiError } from "@/lib/api"
import { loadSummaries } from "@/lib/mail/library"
import { slowed } from "@/lib/pace"
import type { Me, ThreadSummary } from "@/lib/gmail/types"
import { groupThreads, isSystemView, peopleTitle, threadInView, viewTitle, type Conversation } from "@/lib/mail/conversations"
import { canPreview, criteriaRequest, fits, isEmpty, needsReading, tidy } from "@/lib/mail/criteria"
import { configureOutbox, outbox } from "@/lib/mail/outbox"
import { APP_PATH, SITE_NAME } from "@/lib/site"
import { preferences } from "@/lib/store"
import type { Criteria } from "@/lib/validations/views"
import { cn } from "@/lib/utils"

const SettingsDialog = dynamic(() => import("@/components/mail/settings-dialog").then((m) => m.SettingsDialog), { ssr: false })

export function MailApp({ googleReady, likelySignedIn }: { googleReady: boolean; likelySignedIn: boolean }) {
  const me = useMe()
  if (me.data) return <Mailbox me={me.data} />
  if (me.isPending) return likelySignedIn ? <AppSkeleton /> : <Welcome googleReady={googleReady} expired={false} />
  if (me.error instanceof ApiError && me.error.status === 401) return <Welcome googleReady={googleReady} expired={likelySignedIn && googleReady} />
  return <main className="flex h-dvh items-center justify-center"><LoadError message={me.error.message} onRetry={() => void me.refetch()} /></main>
}

const NO_LABELS: never[] = []
const NO_CRITERIA: Criteria = {}

/** Gmail limite les lectures à la minute : mieux vaut le dire que laisser croire à un blocage. */
function Slowed() {
  const waiting = slowed.use()
  return (
    <p role="status" className={cn("shrink-0 border-t bg-muted px-4 py-2 text-sm text-muted-foreground", !waiting && "hidden")}>
      {waiting ? "Gmail demande une petite pause. La suite arrive toute seule." : null}
    </p>
  )
}

function Mailbox({ me }: { me: Me }) {
  const client = useQueryClient()
  const actions = useMailActions()
  const { grouping } = preferences.use()
  const isMobile = useIsMobile()
  const wide = useMedia("(min-width: 1400px)")
  const mine = useMemo(() => new Set(me.aliases), [me.aliases])
  const labels = useLabels().data ?? NO_LABELS
  useSync(me)
  useVisibleHeight()

  /* --- Navigation : l'adresse porte le dossier et la discussion, le bouton retour du téléphone fonctionne. --- */

  const params = useSearchParams()
  const { views, save: saveView, remove: removeView } = useViews(me)
  const place = params.get("v") ?? "INBOX"
  const saved = views.find((v) => v.id === place)
  // Le libellé où cherchait une vue peut avoir été supprimé : elle ne trouve alors plus rien.
  const homeless = Boolean(saved && labels.length && saved.scope !== "ALL" && !isSystemView(saved.scope) && !labels.some((l) => l.id === saved.scope))
  const view = homeless ? "ALL" : (saved?.scope ?? place)
  const openKey = params.get("c")
  const pushed = useRef(false)
  const go = useCallback((next: { v?: string; c?: string | null }, how: "push" | "replace") => {
    const url = new URLSearchParams(window.location.search)
    if (next.v) {
      if (next.v === "INBOX") url.delete("v")
      else url.set("v", next.v)
    }
    if (next.c === null) url.delete("c")
    else if (next.c) url.set("c", next.c)
    const query = url.toString()
    window.history[how === "push" ? "pushState" : "replaceState"](null, "", query ? `${APP_PATH}?${query}` : APP_PATH)
  }, [])

  /** Critères changés à la main. Ils valent pour l'endroit où on est, pas pour le suivant. */
  const [edited, setEdited] = useState<{ place: string; criteria: Criteria } | null>(null)
  const criteria = useMemo(() => tidy(edited?.place === place ? edited.criteria : (saved?.criteria ?? NO_CRITERIA)), [edited, place, saved])
  /** La discussion ouverte depuis cette liste : elle y reste, même si la lire la fait sortir du filtre. */
  const [held, setHeld] = useState<string | null>(null)
  const changeCriteria = useCallback((next: Criteria | null) => {
    setHeld(null)
    setEdited(next && { place, criteria: next })
  }, [place])

  const quiet = useRef(false)
  /** Résultat de recherche ouvert : la discussion se cale sur ce message, pas sur le dernier. */
  const [aim, setAim] = useState<{ key: string; message: string } | null>(null)
  const listed = useRef<Conversation[]>([])
  const open = useCallback((key: string, silently = false) => {
    quiet.current = silently
    const row = listed.current.find((c) => c.key === key)
    const hit = row?.hit
    setHeld(row ? key : null)
    setAim(hit ? { key, message: hit.id } : null)
    const already = new URLSearchParams(window.location.search).has("c")
    if (!already) pushed.current = true
    go({ c: key }, already ? "replace" : "push")
  }, [go])
  const close = useCallback(() => {
    if (!new URLSearchParams(window.location.search).has("c")) return
    if (pushed.current) {
      pushed.current = false
      window.history.back()
    } else go({ c: null }, "replace")
  }, [go])
  const setView = useCallback((v: string) => {
    pushed.current = false
    setSearchText("")
    setEdited(null)
    go({ v, c: null }, new URLSearchParams(window.location.search).get("v") === v ? "replace" : "push")
  }, [go])
  useEffect(() => {
    const onPop = () => { pushed.current = false }
    window.addEventListener("popstate", onPop)
    return () => window.removeEventListener("popstate", onPop)
  }, [])

  /* --- Données --- */

  const [searchText, setSearchText] = useState("")
  const settled = useDebounced(searchText.trim(), 350)
  const search = searchText.trim() ? settled : ""
  // On attend la fin de la frappe pour interroger Gmail ; une pastille, elle, agit tout de suite.
  const typing = JSON.stringify([place, criteria.who, criteria.words, criteria.without])
  const calm = useDebounced(typing, 350) === typing || edited?.place !== place
  const wanted = useMemo(() => (homeless ? { q: "label:pli-libelle-supprime" } : criteriaRequest(search ? "ALL" : view, criteria, labels)), [homeless, search, view, criteria, labels])
  const [asked, setAsked] = useState(wanted)
  if (calm && asked !== wanted) setAsked(wanted)
  const list = useThreads(view, search, calm ? wanted : asked, canPreview(criteria))
  const hits = useSearchHits(search)
  const conversations = useMemo(() => {
    const groups = groupThreads(list.threads, mine, grouping, search ? "ALL" : view)
      .filter((group) => (held === group.key && openKey === held) || fits(group, criteria, mine))
    if (!hits.size) return groups
    return groups.map((group) => {
      const hit = group.threads.flatMap((t) => t.messages).filter((m) => hits.has(m.id)).sort((a, b) => b.date - a.date)[0]
      return hit ? { ...group, hit } : group
    })
  }, [list.threads, mine, grouping, search, view, hits, criteria, held, openKey])
  useEffect(() => { listed.current = conversations }, [conversations])
  const draftOf = useDraftsByConversation(mine)
  const current = useOpenConversation(openKey, conversations, mine, search ? "INBOX" : view)
  const identity = useMemo(() => {
    if (!openKey) return null
    if (current.conversation) return current.conversation
    const { kind, people } = fromKey(openKey)
    return { kind, people, title: openKey.startsWith("t:") ? "Discussion" : peopleTitle(kind, people) }
  }, [openKey, current.conversation])

  // Dans la corbeille ou les spams, une discussion restaurée n'a plus rien à montrer.
  const gone = Boolean(openKey) && !current.conversation && !current.isLoading && list.isSuccess && (view === "TRASH" || view === "SPAM")
  useEffect(() => { if (gone) close() }, [gone, close])

  const inboxUnread = labels.find((l) => l.id === "INBOX")?.unread ?? 0
  useEffect(() => {
    document.title = `${inboxUnread ? `(${inboxUnread}) ` : ""}${search ? "Recherche" : (saved?.name ?? viewTitle(place, labels))} · ${SITE_NAME}`
  }, [inboxUnread, place, saved, labels, search])

  // Un dossier inconnu (libellé ou vue supprimés, vieux lien) ramène aux discussions.
  useEffect(() => {
    if (labels.length && !saved && !isSystemView(place) && !labels.some((l) => l.id === place)) go({ v: "INBOX", c: null }, "replace")
  }, [labels, place, saved, go])

  useEffect(() => {
    configureOutbox(async (pending, result) => {
      const threads = await loadSummaries([result.threadId])
      await Promise.all([upsertThreads(client, threads, me), pending.input.draftId ? client.invalidateQueries({ queryKey: keys.drafts }) : null])
    })
    const warn = (event: BeforeUnloadEvent) => { if (outbox.get().length) event.preventDefault() }
    window.addEventListener("beforeunload", warn)
    return () => window.removeEventListener("beforeunload", warn)
  }, [client, me])

  /* --- Fenêtres --- */

  const [composing, setComposing] = useState<ComposeState | null>(null)
  const [labelling, setLabelling] = useState<ThreadSummary[] | null>(null)
  const [settings, setSettings] = useState<SettingsRequest | null>(null)
  const [menu, setMenu] = useState(false)
  const [viewDraft, setViewDraft] = useState<ViewDraft | null>(null)
  const [question, setQuestion] = useState<ConfirmRequest | null>(null)
  const [asking, setAsking] = useState(false)
  const [info, setInfo] = useState(false)
  const [shortcuts, setShortcuts] = useState(false)
  const composeId = useRef(0)
  const startCompose = useCallback((state: Omit<ComposeState, "id">) => setComposing({ ...state, id: ++composeId.current }), [])

  const order = useRef<string[]>([])
  const onOrder = useCallback((next: string[]) => { order.current = next }, [])
  const openRef = useRef(openKey)
  openRef.current = openKey

  const scope = useCallback((conversation: Conversation) => {
    // Filtrée ou cherchée, la liste ne montre qu'une partie des sujets : on ne trie que ceux-là.
    const shown = search || !isEmpty(criteria) ? (listed.current.find((c) => c.key === conversation.key)?.threads ?? []) : []
    if (shown.length) return shown
    const here = conversation.threads.filter((t) => threadInView(t, view))
    return here.length ? here : conversation.threads
  }, [search, view, criteria])

  const dismiss = useCallback((conversation: Conversation, how: "archive" | "trash" | "spam") => {
    if (openRef.current === conversation.key) {
      const at = order.current.indexOf(conversation.key)
      const next = at >= 0 ? (order.current[at + 1] ?? order.current[at - 1]) : undefined
      if (next && !window.matchMedia(SOLO).matches) open(next, true)
      else close()
    }
    const threads = scope(conversation)
    if (how === "archive") actions.archive(threads)
    else if (how === "spam") actions.spam(threads)
    else void actions.trash(threads)
  }, [actions, open, close, scope])

  const context = useMemo<MailContextValue>(
    () => ({
      me, mine, labels, actions, view, place, setView, views, saved, saveView, removeView, search, openKey, open, quiet, draftOf, close, dismiss, scope, isMobile,
      openShortcuts: () => setShortcuts(true),
      compose: (request = {}) => startCompose({ request }),
      openLabels: setLabelling,
      openSettings: (request = { tab: "general" }) => setSettings(request),
      openMenu: () => setMenu(true),
      // Un filtre en cours est un bon point de départ.
      openView: (draft) => setViewDraft(draft ?? (saved || search || isEmpty(criteria) ? {} : { scope: view, criteria })),
      confirm: (request) => { setQuestion(request); setAsking(true) },
    }),
    [me, mine, labels, actions, view, place, setView, views, saved, saveView, removeView, search, openKey, open, draftOf, close, dismiss, scope, isMobile, startCompose, criteria],
  )

  /* --- Raccourcis --- */

  const searchRef = useRef<HTMLInputElement>(null)
  const conversation = current.conversation
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      // Sur un clavier AZERTY, # et / passent par AltGr, que Windows présente comme Ctrl + Alt.
      const altGr = event.getModifierState("AltGraph")
      if (!altGr && (event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault()
        return searchRef.current?.focus()
      }
      if ((!altGr && (event.metaKey || event.ctrlKey || event.altKey)) || event.defaultPrevented) return
      const target = event.target as HTMLElement
      if (document.querySelector("[role=dialog],[role=alertdialog],[role=menu],[role=listbox]")) return
      const field = target.closest<HTMLElement>("input,textarea,select,[contenteditable]")
      if (event.key === "Escape") {
        if (field) field.blur()
        else close()
        return
      }
      // Le champ de saisie prend le focus à l'ouverture : tant qu'il est vide, les flèches changent de discussion.
      const empty = field instanceof HTMLTextAreaElement && !field.value && event.key.startsWith("Arrow")
      if (field && !empty) return
      const step = event.key === "ArrowDown" || event.key === "j" ? 1 : event.key === "ArrowUp" || event.key === "k" ? -1 : 0
      const run: Record<string, (() => void) | undefined> = {
        "/": () => searchRef.current?.focus(),
        "?": () => setShortcuts(true),
        c: () => startCompose({ request: {} }),
        n: () => startCompose({ request: {} }),
        r: () => document.querySelector<HTMLElement>("[aria-label='Écrire un message']")?.focus(),
        e: conversation && (() => dismiss(conversation, "archive")),
        "#": conversation && (() => dismiss(conversation, "trash")),
        Delete: conversation && (() => dismiss(conversation, "trash")),
        l: conversation && (() => setLabelling(scope(conversation))),
        u: conversation && (() => { close(); actions.markUnread(conversation.threads, mine) }),
      }
      if (step) {
        const at = openRef.current ? order.current.indexOf(openRef.current) : -1
        const next = order.current[at < 0 ? 0 : at + step]
        if (!next) return
        event.preventDefault()
        open(next, true)
        document.querySelector(`[data-row="${CSS.escape(next)}"]`)?.scrollIntoView({ block: "nearest" })
      } else if (run[event.key]) {
        event.preventDefault()
        // Une touche gardée enfoncée ne doit pas trier toute la pile.
        if (!event.repeat) run[event.key]?.()
      }
    }
    window.addEventListener("keydown", onKey)
    return () => window.removeEventListener("keydown", onKey)
  }, [conversation, dismiss, scope, close, open, actions, mine, startCompose])

  const { fetchNextPage, refetch } = list
  const loadMore = useCallback(() => void fetchNextPage(), [fetchNextPage])
  const panel = identity ? (
    <InfoPanel
      conversation={conversation}
      kind={identity.kind}
      title={identity.title}
      people={identity.people}
      onClose={() => setInfo(false)}
      onSearch={(text) => {
        setInfo(false)
        if (isMobile) close()
        setSearchText(text)
        requestAnimationFrame(() => searchRef.current?.focus())
      }}
    />
  ) : null

  return (
    <MailContext value={context}>
      <div className="flex h-(--app-height,100dvh) overflow-hidden">
        <Sidebar />
        <div className={cn("flex min-h-0 w-full shrink-0 flex-col duo:w-80 duo:border-r lg:w-90 min-[1800px]:w-108", openKey && "hidden duo:flex")}>
          <div className="min-h-0 flex-1">
            <ConversationList
              conversations={conversations}
              status={list.status}
              error={list.error}
              criteria={criteria}
              onCriteria={changeCriteria}
              waiting={list.isPlaceholderData || !calm}
              slowPages={needsReading(criteria) ? (list.data?.pages.length ?? 0) : 0}
              hasMore={list.hasNextPage}
              loadingMore={list.isFetchingNextPage}
              loadMore={loadMore}
              retry={() => void refetch()}
              searchText={searchText}
              onSearch={setSearchText}
              searchRef={searchRef}
              onOrder={onOrder}
            />
          </div>
          <Slowed />
          <div className="shrink-0 flat:flex flat:border-t">
            {me.demo ? <DemoStrip /> : null}
            <MobileTabs />
          </div>
        </div>
        {openKey && identity ? (
          <main className="flex min-w-0 flex-1 duration-200 solo:animate-in solo:slide-in-from-right-10 solo:fade-in-0">
            <ChatPane
              key={`${openKey} ${aim?.key === openKey ? aim.message : ""}`}
              aim={aim?.key === openKey ? aim.message : undefined}
              {...current}
              conversationKey={openKey}
              kind={identity.kind}
              title={identity.title}
              people={identity.people}
              infoOpen={info}
              onInfo={() => setInfo((v) => !v)}
            />
            {info && wide ? <aside aria-label="Infos de la discussion" className="w-80 shrink-0 border-l">{panel}</aside> : null}
          </main>
        ) : (
          <NoConversation />
        )}
      </div>

      <Sheet open={info && !wide && Boolean(openKey)} onOpenChange={setInfo}>
        <SheetContent showCloseButton={false} aria-describedby={undefined} className="gap-0 data-[side=right]:w-full data-[side=right]:border-0 data-[side=right]:sm:max-w-[calc(24rem+env(safe-area-inset-right))]">
          <SheetTitle className="sr-only">Infos de la discussion</SheetTitle>
          {panel}
        </SheetContent>
      </Sheet>
      <MobileMenu open={menu && isMobile} onOpenChange={setMenu} />
      <ComposeDialog state={composing} onClose={() => setComposing(null)} reopen={startCompose} />
      <ViewDialog draft={viewDraft} onClose={() => setViewDraft(null)} />
      <ShortcutsDialog open={shortcuts} onClose={() => setShortcuts(false)} />
      <LabelDialog threads={labelling} onClose={() => setLabelling(null)} />
      {settings ? <SettingsDialog request={settings} onClose={() => setSettings(null)} /> : null}
      <AlertDialog open={asking} onOpenChange={setAsking}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>{question?.title}</AlertDialogTitle>
            <AlertDialogDescription>{question?.description}</AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel className="h-11 mouse:h-9">Annuler</AlertDialogCancel>
            <AlertDialogAction variant={question?.safe ? "default" : "destructive"} className="h-11 mouse:h-9" onClick={() => question?.onConfirm()}>{question?.action}</AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </MailContext>
  )
}
