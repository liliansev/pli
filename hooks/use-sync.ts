"use client"

import { useEffect, useRef } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { api, ApiError } from "@/lib/api"
import type { Me } from "@/lib/gmail/types"
import { displayName, stripSubjectPrefix } from "@/lib/mail/format"
import { loadSummaries } from "@/lib/mail/library"
import { preferences } from "@/lib/store"
import { keys, removeThreads, upsertThreads } from "@/hooks/use-mailbox"

const EVERY = 12_000

/** Relève les changements de la boîte tant que l'onglet est visible, et dès qu'on y revient. */
export function useSync(me: Me) {
  const client = useQueryClient()
  const historyId = useRef(me.historyId)

  useEffect(() => {
    let busy = false
    let stopped = false
    // Un message n'est annoncé qu'une fois, même s'il change encore (lu, étiqueté).
    const announced = new Set<string>()
    const startedAt = Date.now()

    const run = async () => {
      if (busy || stopped || (document.hidden && !preferences.get().notifications)) return
      busy = true
      try {
        const result = await api.sync(historyId.current)
        if (stopped) return
        if (result.reset) {
          historyId.current = result.historyId
          for (const root of ["threads", "history", "thread", "labels", "drafts"]) void client.invalidateQueries({ queryKey: [root] })
          return
        }
        const threads = result.changed.length ? await loadSummaries(result.changed, { priority: "reading" }) : []
        if (stopped) return
        // Le repère n'avance qu'une fois les changements lus : un raté se rattrape au passage suivant.
        historyId.current = result.historyId
        if (result.changed.length) {
          const found = new Set(threads.map((t) => t.id))
          const removed = result.changed.filter((id) => !found.has(id))
          if (removed.length) removeThreads(client, removed)
          void upsertThreads(client, threads, me)
          void client.invalidateQueries({ queryKey: keys.labels })
          if (removed.length || threads.some((t) => t.messages.some((m) => m.labelIds.includes("DRAFT")))) {
            void client.invalidateQueries({ queryKey: keys.drafts })
          }
          for (const message of threads.flatMap((t) => t.messages)) {
            const incoming = message.labelIds.includes("INBOX") && message.labelIds.includes("UNREAD")
            if (!incoming || message.date < startedAt || announced.has(message.id)) continue
            announced.add(message.id)
            if (document.hidden && preferences.get().notifications && "Notification" in window && Notification.permission === "granted") {
              new Notification(displayName(message.from), { body: stripSubjectPrefix(message.subject) || message.snippet, tag: message.threadId })
            }
          }
        }
      } catch (error) {
        if (error instanceof ApiError && error.status === 401) void client.invalidateQueries({ queryKey: keys.me })
        else console.warn("Synchronisation manquée, nouvel essai bientôt", error)
      } finally {
        busy = false
      }
    }

    const timer = setInterval(run, EVERY)
    const onFocus = () => void run()
    window.addEventListener("focus", onFocus)
    document.addEventListener("visibilitychange", onFocus)
    return () => {
      stopped = true
      clearInterval(timer)
      window.removeEventListener("focus", onFocus)
      document.removeEventListener("visibilitychange", onFocus)
    }
  }, [client, me])
}
