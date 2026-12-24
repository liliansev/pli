import { api } from "@/lib/api"
import { createStore, preferences } from "@/lib/store"
import type { Outgoing } from "@/lib/validations/mail"

export type Pending = {
  id: string
  conversationKey: string
  input: Outgoing
  files: File[]
  createdAt: number
  sendAt: number
  status: "waiting" | "sending" | "failed"
  error?: string
}

/** Messages partis de l'écran mais pas encore chez Gmail : c'est là que vit l'annulation d'envoi. */
export const outbox = createStore<Pending[]>([])

const timers = new Map<string, ReturnType<typeof setTimeout>>()
let onSent: (pending: Pending, result: { id: string; threadId: string }) => Promise<void> = async () => {}

export const configureOutbox = (handler: typeof onSent) => {
  onSent = handler
}

const update = (id: string, patch: Partial<Pending>) =>
  outbox.set((list) => list.map((p) => (p.id === id ? { ...p, ...patch } : p)))
const drop = (id: string) => outbox.set((list) => list.filter((p) => p.id !== id))

async function deliver(id: string) {
  timers.delete(id)
  const pending = outbox.get().find((p) => p.id === id)
  if (!pending || pending.status === "sending") return
  update(id, { status: "sending", error: undefined })
  try {
    const result = await api.send(pending.input, pending.files)
    try {
      await onSent(pending, result)
    } catch (error) {
      // Le mail est parti : un raté d'affichage ne doit jamais proposer de le renvoyer.
      console.error("Message envoyé, mais relecture impossible", error)
    }
    drop(id)
  } catch (error) {
    update(id, { status: "failed", error: error instanceof Error ? error.message : "L'envoi a échoué." })
  }
}

export function enqueue(conversationKey: string, input: Outgoing, files: File[] = []) {
  const id = crypto.randomUUID()
  const delay = input.reaction ? 0 : preferences.get().undoSeconds * 1000
  const now = Date.now()
  outbox.set((list) => [...list, { id, conversationKey, input, files, createdAt: now, sendAt: now + delay, status: "waiting" }])
  timers.set(id, setTimeout(() => void deliver(id), delay))
  return id
}

/** Reprend un message tant qu'il n'est pas parti (ou qu'il a échoué). */
export function recall(id: string) {
  const pending = outbox.get().find((p) => p.id === id)
  if (!pending || pending.status === "sending") return undefined
  clearTimeout(timers.get(id))
  timers.delete(id)
  drop(id)
  return pending
}

export const retry = (id: string) => void deliver(id)

export function sendNow(id: string) {
  clearTimeout(timers.get(id))
  void deliver(id)
}
