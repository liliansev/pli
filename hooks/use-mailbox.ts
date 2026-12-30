"use client"

import { useMemo } from "react"
import {
  queryOptions, useInfiniteQuery, useQuery, useQueryClient, type InfiniteData, type QueryClient,
} from "@tanstack/react-query"
import { toast } from "sonner"
import { api, type ThreadPage } from "@/lib/api"
import type { DraftSummary, Me, MessageMeta, Thread, ThreadSummary } from "@/lib/gmail/types"
import {
  conversationKey, groupThreads, historyQuery, threadInView, viewQuery, type Conversation, type ConversationKind, type Grouping,
} from "@/lib/mail/conversations"
import { loadMessage, loadPage, loadSummaries, loadThread, openLibrary } from "@/lib/mail/library"
import { pause } from "@/lib/pace"
import { createStore } from "@/lib/store"

type Pages = InfiniteData<ThreadPage>
type MessagePatch = (message: MessageMeta) => string[]

export const keys = {
  me: ["me"] as const,
  labels: ["labels"] as const,
  drafts: ["drafts"] as const,
  settings: ["settings"] as const,
  threads: (view: string, search: string) => ["threads", view, search] as const,
  history: (query: string) => ["history", query] as const,
  thread: (id: string) => ["thread", id] as const,
}

export const useMe = () =>
  useQuery({
    queryKey: keys.me,
    queryFn: async () => {
      const me = await api.me()
      await openLibrary(me)
      return me
    },
    staleTime: Infinity,
  })
/** Un fil et le contenu de ses messages. */
export const threadQuery = (id: string) =>
  queryOptions({ queryKey: keys.thread(id), queryFn: ({ signal }) => loadThread(id, { priority: "reading", signal }), staleTime: Infinity })
export const useLabels = () =>
  useQuery({ queryKey: keys.labels, queryFn: api.labels, staleTime: 60_000, select: (d) => d.labels })
/** Brouillons abandonnés, encore récupérables : cachés tout de suite, effacés chez Gmail à la fin du délai. */
export const discardedDrafts = createStore<string[]>([])

export function useDrafts(enabled = true) {
  const discarded = discardedDrafts.use()
  const query = useInfiniteQuery({
    queryKey: keys.drafts,
    queryFn: ({ pageParam, signal }) => api.drafts(pageParam, { priority: "reading", signal }),
    initialPageParam: "",
    getNextPageParam: (page) => page.nextPageToken,
    enabled,
    staleTime: 60_000,
  })
  const drafts = useMemo(
    () => query.data?.pages.flatMap((page) => page.drafts).filter((draft) => !discarded.includes(draft.id)) ?? [],
    [query.data, discarded],
  )
  return { ...query, drafts }
}

/**
 * Les brouillons rangés par discussion : par fil quand c'est une réponse, sinon par destinataires.
 * Seuls les plus récents comptent, un brouillon oublié depuis des mois n'a pas à remonter partout.
 */
export function useDraftsByConversation(mine: Set<string>) {
  const { drafts } = useDrafts(useDraftCount() > 0)
  return useMemo(() => {
    const byThread = new Map<string, DraftSummary>()
    const byKey = new Map<string, DraftSummary>()
    for (const draft of drafts) {
      const { threadId, to, cc } = draft.message
      if (!byThread.has(threadId)) byThread.set(threadId, draft)
      const people = [...new Set([...to, ...cc].map((a) => a.email).filter((e) => !mine.has(e)))].sort()
      const key = people.length > 1 ? `g:${people.join("+")}` : people.length ? `p:${people[0]}` : ""
      if (key && !byKey.has(key)) byKey.set(key, draft)
    }
    return (key: string, threads: ThreadSummary[] = []) => threads.map((t) => byThread.get(t.id)).find(Boolean) ?? byKey.get(key)
  }, [drafts, mine])
}

/** Pendant une recherche, quels messages ont répondu, par fil. */
export function useSearchHits(search: string) {
  const { data } = useQuery({
    queryKey: ["matches", search],
    queryFn: ({ signal }) => api.matches(search, { priority: "reading", signal }),
    enabled: Boolean(search),
    staleTime: 60_000,
  })
  return useMemo(() => new Set(search ? data?.messages.map((m) => m.id) : []), [data, search])
}

/** Le contenu d'un message trouvé, seulement si son aperçu ne montre pas déjà le mot cherché. */
export const useFoundMessage = (id: string, enabled: boolean) =>
  useQuery({
    queryKey: ["found", id],
    queryFn: ({ signal }) => loadMessage(id, { priority: "background", signal }),
    enabled,
    staleTime: Infinity,
  }).data

/** Gmail donne le compte sans qu'on ait à lire les brouillons. */
export function useDraftCount() {
  const discarded = discardedDrafts.use().length
  const total = useLabels().data?.find((l) => l.id === "DRAFT")?.total ?? 0
  return Math.max(0, total - discarded)
}

export const useSettings = (enabled = true) => useQuery({ queryKey: keys.settings, queryFn: api.settings, enabled })

/** La réponse automatique de Gmail, si elle part en ce moment. Un rappel : s'il ne se charge pas, on n'en fait pas une erreur. */
export function useAway() {
  const { data } = useQuery({ queryKey: keys.settings, queryFn: api.settings, staleTime: 10 * 60_000, retry: false })
  const { enableAutoReply, startTime, endTime } = data?.vacation ?? {}
  const now = Date.now()
  if (!enableAutoReply || (startTime && Number(startTime) > now) || (endTime && Number(endTime) <= now)) return null
  // Gmail s'arrête au début du jour indiqué : le dernier jour d'absence est la veille.
  return { last: endTime ? Number(endTime) - 43_200_000 : undefined }
}

export type Asked = { label?: string; q?: string }

/** Fils d'un dossier, d'une recherche ou d'un filtre, triés selon leurs libellés du moment. */
export function useThreads(view: string, search: string, asked: Asked | null = null, preview = false) {
  const client = useQueryClient()
  const request: Asked = search ? { label: asked?.label, q: [search, asked?.q].filter(Boolean).join(" ") } : (asked ?? viewQuery(view))
  const special = search || asked ? [request.label, request.q].filter(Boolean).join(" · ") : ""
  const query = useInfiniteQuery({
    queryKey: keys.threads(view, special),
    queryFn: ({ pageParam, signal }) => loadPage({ ...request, pageToken: pageParam }, { priority: "reading", signal }),
    placeholderData: (): InfiniteData<ThreadPage, string> | undefined => (asked && !search && preview ? client.getQueryData(keys.threads(view, "")) : undefined),
    initialPageParam: "",
    getNextPageParam: (page) => page.nextPageToken,
    enabled: view !== "DRAFT" || Boolean(search),
    staleTime: 60_000,
  })
  const threads = useMemo(() => {
    const seen = new Map<string, ThreadSummary>()
    for (const page of query.data?.pages ?? []) for (const t of page.threads) seen.set(t.id, t)
    return [...seen.values()].filter((t) => threadInView(t, search ? "ALL" : view, Boolean(search)))
  }, [query.data, search, view])
  return { ...query, threads }
}

const KINDS: Record<string, ConversationKind> = { p: "person", g: "group", c: "channel" }

/** Lien direct ou discussion sortie du dossier : la clé suffit pour savoir de qui il s'agit. */
export function fromKey(key: string): Pick<Conversation, "kind" | "people"> {
  const people = key.slice(2).split("+").map((email) => ({ name: "", email }))
  return KINDS[key[0]] && key[1] === ":" ? { kind: KINDS[key[0]], people } : { kind: "self", people: [] }
}

const HISTORY = 10

/** La discussion ouverte, avec tous les échanges au-delà du dossier affiché. */
export function useOpenConversation(key: string | null, listed: Conversation[], mine: Set<string>, view: string) {
  const live = key ? listed.find((c) => c.key === key) : undefined
  const elsewhere = view === "SPAM" || view === "TRASH"
  const threadId = key?.startsWith("t:") ? key.slice(2) : ""
  const text = !key || elsewhere ? "" : threadId ? key : historyQuery(live ?? fromKey(key))
  const query = useInfiniteQuery({
    queryKey: keys.history(text),
    queryFn: async ({ pageParam, signal }): Promise<ThreadPage> => {
      if (threadId) return { threads: await loadSummaries([threadId], { priority: "reading", signal }) }
      // En passant vite d'une discussion à l'autre, on ne va pas chercher l'historique de chacune.
      if (live) await pause(250, signal)
      return loadPage({ q: text, pageToken: pageParam, max: HISTORY }, { priority: live ? "background" : "reading", signal })
    },
    initialPageParam: "",
    getNextPageParam: (page) => page.nextPageToken,
    enabled: Boolean(text),
    staleTime: 60_000,
  })
  const conversation = useMemo((): Conversation | undefined => {
    if (!key) return undefined
    const grouping: Grouping = threadId ? "subject" : "person"
    const all = new Map<string, ThreadSummary>()
    for (const page of text ? (query.data?.pages ?? []) : []) {
      for (const t of page.threads) if (conversationKey(t, mine, grouping) === key) all.set(t.id, t)
    }
    for (const t of live?.threads ?? []) all.set(t.id, t)
    const found = groupThreads([...all.values()], mine, grouping, elsewhere ? view : "ALL").find((c) => c.key === key)
    if (!found) return undefined
    return { ...found, threads: found.threads.toSorted((a, b) => (a.messages.at(-1)?.date ?? 0) - (b.messages.at(-1)?.date ?? 0)) }
  }, [key, threadId, text, query.data, live, mine, elsewhere, view])
  return {
    conversation,
    isLoading: Boolean(text) && query.isPending,
    error: conversation ? null : query.error,
    retry: () => void query.refetch(),
    hasOlder: query.hasNextPage,
    loadingOlder: query.isFetchingNextPage,
    loadOlder: () => void query.fetchNextPage(),
  }
}

export type OpenConversation = ReturnType<typeof useOpenConversation>

/* --- Mises à jour du cache --- */

const sameLabels = (a: string[], b: string[]) => a.length === b.length && a.every((l) => b.includes(l))

function mapSummaries(client: QueryClient, change: (thread: ThreadSummary) => ThreadSummary | null) {
  for (const root of ["threads", "history"]) {
    client.setQueriesData<Pages>({ queryKey: [root] }, (data) =>
      data && {
        ...data,
        pages: data.pages.map((page) => ({ ...page, threads: page.threads.flatMap((t) => change(t) ?? []) })),
      },
    )
  }
}

function patchLabels(client: QueryClient, targets: (message: MessageMeta) => boolean, patch: MessagePatch) {
  const apply = <M extends MessageMeta, T extends { messages: M[] }>(thread: T): T => {
    let changed = false
    const messages = thread.messages.map((message) => {
      if (!targets(message)) return message
      const labelIds = patch(message)
      if (sameLabels(labelIds, message.labelIds)) return message
      changed = true
      return { ...message, labelIds }
    })
    return changed ? { ...thread, messages } : thread
  }
  mapSummaries(client, (t) => apply<MessageMeta, ThreadSummary>(t))
  client.setQueriesData<Thread>({ queryKey: ["thread"] }, (t) => t && apply<Thread["messages"][number], Thread>(t))
}

/** Pose des fils à jour dans toutes les listes où ils ont leur place. */
export function upsertThreads(client: QueryClient, threads: ThreadSummary[], me: Me) {
  const fresh = new Map(threads.map((t) => [t.id, t]))
  mapSummaries(client, (t) => fresh.get(t.id) ?? t)
  for (const [key, data] of client.getQueriesData<Pages>({ queryKey: ["threads"] })) {
    if (!data?.pages.length) continue
    const [, view, search] = key as ReturnType<typeof keys.threads>
    if (search) continue
    const known = new Set(data.pages.flatMap((p) => p.threads.map((t) => t.id)))
    const missing = threads.filter((t) => !known.has(t.id) && threadInView(t, view))
    if (!missing.length) continue
    client.setQueryData<Pages>(key, {
      ...data,
      pages: data.pages.map((p, i) => (i ? p : { ...p, threads: [...missing, ...p.threads] })),
    })
  }
  // Seul Gmail sait si une nouveauté répond à une recherche ou à un filtre : on lui redemande.
  void client.invalidateQueries({ queryKey: ["threads"], predicate: (q) => Boolean(q.queryKey[2]) })
  // L'historique d'une discussion ouverte n'a pas de règle simple d'appartenance : on le relit.
  const people = new Set(threads.flatMap((t) => t.messages.flatMap((m) => [m.from, ...m.to, ...m.cc].map((a) => a.email))))
  me.aliases.forEach((a) => people.delete(a))
  const history = client.invalidateQueries({ queryKey: ["history"], predicate: (q) => [...people].some((e) => String(q.queryKey[1]).includes(e)) })
  return Promise.all([history, ...threads.map((t) => client.invalidateQueries({ queryKey: keys.thread(t.id) }))])
}

export function removeThreads(client: QueryClient, ids: string[]) {
  const gone = new Set(ids)
  mapSummaries(client, (t) => (gone.has(t.id) ? null : t))
  ids.forEach((id) => client.removeQueries({ queryKey: keys.thread(id) }))
}

export type LabelChange = { threads?: ThreadSummary[]; messageIds?: string[]; add?: string[]; remove?: string[] }

/** Actions sur la boîte. L'écran change tout de suite, Gmail suit, et une erreur remet tout en place. */
export function useMailActions() {
  const client = useQueryClient()

  return useMemo(() => {
    const settle = () => client.invalidateQueries({ queryKey: keys.labels })
    const recover = (error: unknown) => {
      toast.error(error instanceof Error ? error.message : "L'action n'a pas abouti.")
      for (const root of ["threads", "history", "thread"]) void client.invalidateQueries({ queryKey: [root] })
    }
    const notify = (message: string, undo?: () => void) =>
      toast(message, undo && { action: { label: "Annuler", onClick: undo } })

    async function change({ threads = [], messageIds = [], add = [], remove = [] }: LabelChange) {
      const threadIds = threads.map((t) => t.id)
      const inThreads = new Set(threadIds)
      const inMessages = new Set(messageIds)
      patchLabels(
        client,
        (m) => inThreads.has(m.threadId) || inMessages.has(m.id),
        (m) => [...new Set([...m.labelIds, ...add])].filter((l) => !remove.includes(l)),
      )
      try {
        await api.modify({ threadIds, messageIds, add, remove })
        await settle()
      } catch (error) {
        recover(error)
      }
    }

    const carrying = (threads: ThreadSummary[], label: string) =>
      threads.flatMap((t) => t.messages.filter((m) => m.labelIds.includes(label)).map((m) => m.id))

    async function act(threads: ThreadSummary[], action: "trash" | "untrash") {
      const ids = threads.map((t) => t.id)
      const set = new Set(ids)
      patchLabels(client, (m) => set.has(m.threadId), (m) =>
        action === "trash"
          ? [...new Set([...m.labelIds.filter((l) => l !== "INBOX"), "TRASH"])]
          : m.labelIds.filter((l) => l !== "TRASH"),
      )
      try {
        await api.act({ ids, action })
        await settle()
      } catch (error) {
        recover(error)
      }
    }

    const plural = (threads: ThreadSummary[], one: string, many: string) =>
      threads.length > 1 ? many.replace("#", String(threads.length)) : one

    return {
      change,
      archive(threads: ThreadSummary[]) {
        const messageIds = carrying(threads, "INBOX")
        if (!messageIds.length) return
        void change({ threads, remove: ["INBOX"] })
        notify(plural(threads, "Archivé", "# sujets archivés"), () => void change({ messageIds, add: ["INBOX"] }))
      },
      unarchive(threads: ThreadSummary[]) {
        void change({ threads, add: ["INBOX"] })
        notify("Remis dans les discussions", () => void change({ threads, remove: ["INBOX"] }))
      },
      async trash(threads: ThreadSummary[]) {
        const messageIds = carrying(threads, "INBOX")
        const done = act(threads, "trash")
        notify(plural(threads, "Mis à la corbeille", "# sujets mis à la corbeille"), async () => {
          await done
          await act(threads, "untrash")
          if (messageIds.length) await change({ messageIds, add: ["INBOX"] })
        })
        await done
      },
      async untrash(threads: ThreadSummary[]) {
        const done = act(threads, "untrash").then(() => change({ threads, add: ["INBOX"] }))
        notify("Restauré dans les discussions", async () => {
          await done
          await act(threads, "trash")
        })
        await done
      },
      spam(threads: ThreadSummary[]) {
        const messageIds = carrying(threads, "INBOX")
        void change({ threads, add: ["SPAM"], remove: ["INBOX"] })
        notify("Signalé comme spam", () => {
          void change({ threads, remove: ["SPAM"], add: messageIds.length ? ["INBOX"] : [] })
        })
      },
      notSpam(threads: ThreadSummary[]) {
        void change({ threads, remove: ["SPAM"], add: ["INBOX"] })
        notify("Remis dans les discussions", () => void change({ threads, add: ["SPAM"], remove: ["INBOX"] }))
      },
      markRead(threads: ThreadSummary[]) {
        const messageIds = carrying(threads, "UNREAD")
        if (messageIds.length) void change({ messageIds, remove: ["UNREAD"] })
      },
      markUnread(threads: ThreadSummary[], mine: Set<string>) {
        const last = threads
          .flatMap((t) => t.messages)
          .filter((m) => !mine.has(m.from.email) && !m.labelIds.includes("DRAFT"))
          .sort((a, b) => b.date - a.date)[0]
        if (last) void change({ messageIds: [last.id], add: ["UNREAD"] })
      },
      star: (messageId: string, on: boolean) =>
        change({ messageIds: [messageId], ...(on ? { add: ["STARRED"] } : { remove: ["STARRED"] }) }),
      async trashMessage(messageId: string, restore = false) {
        const run = async (action: "trash" | "untrash") => {
          patchLabels(client, (m) => m.id === messageId, (m) =>
            action === "trash" ? [...m.labelIds, "TRASH"] : m.labelIds.filter((l) => l !== "TRASH"),
          )
          try {
            await api.act({ ids: [messageId], action, target: "messages" })
          } catch (error) {
            recover(error)
          }
        }
        await run(restore ? "untrash" : "trash")
        if (!restore) notify("Message mis à la corbeille", () => void run("untrash"))
      },
      /** Sans retour possible : toujours précédé d'une confirmation. */
      async destroy(threads: ThreadSummary[]) {
        const ids = threads.map((t) => t.id)
        removeThreads(client, ids)
        try {
          await api.act({ ids, action: "delete" })
          notify(plural(threads, "Supprimé définitivement", "# sujets supprimés définitivement"))
        } catch (error) {
          recover(error)
        }
      },
    }
  }, [client])
}

export type MailActions = ReturnType<typeof useMailActions>
