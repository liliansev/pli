"use client"

import { useCallback, useEffect, useMemo, useRef, useState } from "react"
import dynamic from "next/dynamic"
import { useSearchParams } from "next/navigation"
import { useQueryClient } from "@tanstack/react-query"
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog"
import { Drawer, DrawerContent, DrawerTitle } from "@/components/ui/drawer"
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet"
import { ChatPane, NoConversation } from "@/components/mail/chat-pane"
import { ComposeDialog, type ComposeState } from "@/components/mail/compose-dialog"
import { MailContext, type ConfirmRequest, type MailContextValue, type SettingsRequest } from "@/components/mail/context"
import { ConversationList, LoadError } from "@/components/mail/conversation-list"
import { DemoStrip } from "@/components/mail/demo-strip"
import { InfoPanel } from "@/components/mail/info-panel"
import { LabelDialog } from "@/components/mail/label-dialog"
import { ShortcutsDialog } from "@/components/mail/shortcuts-dialog"
import { Folders, MobileTabs, Sidebar } from "@/components/mail/sidebar"
import { AppSkeleton } from "@/components/mail/skeletons"
import { Welcome } from "@/components/mail/welcome"
import { useDebounced } from "@/hooks/use-debounced"
import { fromKey, keys, upsertThreads, useDraftsByConversation, useLabels, useMailActions, useMe, useOpenConversation, useSearchHits, useThreads } from "@/hooks/use-mailbox"
import { SOLO, useIsMobile, useMedia } from "@/hooks/use-media"
import { useSync } from "@/hooks/use-sync"
import { useVisibleHeight } from "@/hooks/use-visible-height"
import { ApiError } from "@/lib/api"
import { loadSummaries } from "@/lib/mail/library"
import { slowed } from "@/lib/pace"
import type { Me, ThreadSummary } from "@/lib/gmail/types"
import { groupThreads, isSystemView, peopleTitle, threadInView, viewTitle, type Conversation } from "@/lib/mail/conversations"
import { configureOutbox, outbox } from "@/lib/mail/outbox"
import { APP_PATH, SITE_NAME } from "@/lib/site"
import { preferences } from "@/lib/store"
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
  const view = params.get("v") ?? "INBOX"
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

  const quiet = useRef(false)
  /** Résultat de recherche ouvert : la discussion se cale sur ce message, pas sur le dernier. */
  const [aim, setAim] = useState<{ key: string; message: string } | null>(null)
  const listed = useRef<Conversation[]>([])
  const open = useCallback((key: string, silently = false) => {
    quiet.current = silently
    const hit = listed.current.find((c) => c.key === key)?.hit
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
    go({ v, c: null }, "push")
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
  const list = useThreads(view, search)
  const hits = useSearchHits(search)
  const conversations = useMemo(() => {
    const groups = groupThreads(list.threads, mine, grouping, search ? "ALL" : view)
    if (!hits.size) return groups
    return groups.map((group) => {
      const hit = group.threads.flatMap((t) => t.messages).filter((m) => hits.has(m.id)).sort((a, b) => b.date - a.date)[0]
      return hit ? { ...group, hit } : group
    })
  }, [list.threads, mine, grouping, search, view, hits])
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
    document.title = `${inboxUnread ? `(${inboxUnread}) ` : ""}${search ? "Recherche" : viewTitle(view, labels)} · ${SITE_NAME}`
  }, [inboxUnread, view, labels, search])

  // Un dossier inconnu (libellé supprimé, vieux lien) ramène aux discussions.
  useEffect(() => {
    if (labels.length && !isSystemView(view) && !labels.some((l) => l.id === view)) go({ v: "INBOX", c: null }, "replace")
  }, [labels, view, go])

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
  const [folders, setFolders] = useState(false)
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
    const here = search
      ? (listed.current.find((c) => c.key === conversation.key)?.threads ?? [])
      : conversation.threads.filter((t) => threadInView(t, view))
    return here.length ? here : conversation.threads
  }, [search, view])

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
      me, mine, labels, actions, view, setView, search, openKey, open, quiet, draftOf, close, dismiss, scope, isMobile,
      openShortcuts: () => setShortcuts(true),
      compose: (request = {}) => startCompose({ request }),
      openLabels: setLabelling,
      openSettings: (request = { tab: "general" }) => setSettings(request),
      openFolders: () => setFolders(true),
      confirm: (request) => { setQuestion(request); setAsking(true) },
    }),
    [me, mine, labels, actions, view, setView, search, openKey, open, draftOf, close, dismiss, scope, isMobile, startCompose],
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
      <Drawer open={folders} onOpenChange={setFolders}>
        <DrawerContent aria-describedby={undefined}>
          <DrawerTitle className="edge-6 pt-3 pb-2 text-lg font-bold">Dossiers</DrawerTitle>
          <div className="overflow-y-auto edge-3 pb-[calc(env(safe-area-inset-bottom)+1rem)]"><Folders onPick={() => setFolders(false)} /></div>
        </DrawerContent>
      </Drawer>
      <ComposeDialog state={composing} onClose={() => setComposing(null)} reopen={startCompose} />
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
