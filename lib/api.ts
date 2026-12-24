import type { Draft, DraftSummary, FilterRule, Label, Me, Message, MessageRef, SendAs, SyncResult, Thread, ThreadRef, ThreadSummary, Vacation } from "@/lib/gmail/types"
import { coolDown, reserve, type Priority } from "@/lib/pace"
import type { Outgoing } from "@/lib/validations/mail"

export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message)
  }
}

type Cost = { units?: number; priority?: Priority; signal?: AbortSignal }

/** Toute demande passe ici : on tient le rythme de Gmail, et un refus de débit se retente tout seul. */
async function call<T>(path: string, init?: RequestInit, { units = 5, priority = "action", signal }: Cost = {}): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    await reserve(units, priority, signal)
    let response: Response
    try {
      response = await fetch(`/api${path}`, init)
    } catch {
      throw new ApiError(0, "Pas de connexion. Vérifie ton réseau puis réessaie.")
    }
    // Refusé pour excès de débit, Gmail n'a rien traité : recommencer est sans risque, même pour un envoi.
    if (response.status === 429 && attempt < 3) {
      coolDown(attempt)
      continue
    }
    const data = (await response.json().catch(() => null)) as (T & { error?: string }) | null
    if (!response.ok) throw new ApiError(response.status, data?.error ?? "Gmail ne répond pas. Réessaie.")
    return data as T
  }
}

const json = (method: string, body: unknown): RequestInit => ({
  method,
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify(body),
})

function form(input: Outgoing, files: File[]) {
  const data = new FormData()
  data.set("data", JSON.stringify(input))
  for (const file of files) data.append("files", file)
  return data
}

export type ThreadPage = { threads: ThreadSummary[]; nextPageToken?: string }
export type Settings = { vacation: Vacation; sendAs: SendAs[]; filters: FilterRule[] }

export const api = {
  me: () => call<Me>("/me"),
  /** Seulement les identifiants et leur version. Pour les afficher, passer par `lib/mail/library`. */
  threads(params: { label?: string; q?: string; pageToken?: string; max?: number }, cost?: Cost) {
    const query = new URLSearchParams(Object.entries(params).flatMap(([key, value]) => (value ? [[key, String(value)]] : [])))
    return call<{ threads: ThreadRef[]; nextPageToken?: string }>(`/threads?${query}`, undefined, { ...cost, units: 10 })
  },
  /** Les messages précis qui répondent à une recherche. */
  matches: (q: string, cost?: Cost) =>
    call<{ messages: MessageRef[] }>(`/messages?${new URLSearchParams({ q, max: "100" })}`, undefined, { ...cost, units: 5 }),
  summaries: (ids: string[], cost?: Cost) =>
    call<{ threads: ThreadSummary[]; missing: string[] }>(`/threads/batch?ids=${ids.join(",")}`, undefined, { ...cost, units: 40 * ids.length }),
  messages: (ids: string[], cost?: Cost) =>
    call<{ messages: Message[]; missing: string[] }>(`/messages/batch?ids=${ids.join(",")}`, undefined, { ...cost, units: 60 * ids.length }),
  thread: (id: string, cost?: Cost) => call<Thread>(`/threads/${id}`, undefined, { ...cost, units: 120 }),
  modify: (body: { threadIds?: string[]; messageIds?: string[]; add?: string[]; remove?: string[] }) =>
    call("/threads/modify", json("POST", body), { units: 50 + 10 * (body.threadIds?.length ?? 0) }),
  act: (body: { ids: string[]; action: "trash" | "untrash" | "delete"; target?: "threads" | "messages" }) =>
    call("/threads/action", json("POST", body), { units: 20 * body.ids.length }),
  sync: (since: string) => call<SyncResult>(`/sync?since=${since}`),
  send: (input: Outgoing, files: File[] = []) =>
    call<{ id: string; threadId: string }>("/send", { method: "POST", body: form(input, files) }, { units: 160 }),
  drafts: (pageToken: string, cost?: Cost) =>
    call<{ drafts: DraftSummary[]; nextPageToken?: string }>(`/drafts${pageToken ? `?pageToken=${pageToken}` : ""}`, undefined, { ...cost, units: 405 }),
  draft: (id: string) => call<Draft>(`/drafts/${id}`, undefined, { units: 60 }),
  saveDraft: (input: Outgoing, files: File[], id?: string) =>
    call<{ id: string }>(id ? `/drafts/${id}` : "/drafts", { method: id ? "PUT" : "POST", body: form(input, files) }),
  deleteDraft: (id: string) => call(`/drafts/${id}`, { method: "DELETE" }),
  labels: () => call<{ labels: Label[] }>("/labels", undefined, { units: 20 }),
  createLabel: (body: { name: string; color?: Label["color"] }) => call<Label>("/labels", json("POST", body)),
  updateLabel: (id: string, body: { name: string; color?: Label["color"] }) => call<Label>(`/labels/${id}`, json("PATCH", body)),
  deleteLabel: (id: string) => call(`/labels/${id}`, { method: "DELETE" }),
  settings: () => call<Settings>("/settings"),
  saveVacation: (body: Vacation) => call<Vacation>("/settings/vacation", json("PUT", body)),
  saveSignature: (body: { email: string; signature: string }) => call<SendAs>("/settings/signature", json("PATCH", body)),
  createFilter: (body: Omit<FilterRule, "id">) => call<FilterRule>("/settings/filters", json("POST", body)),
  deleteFilter: (id: string) => call(`/settings/filters/${id}`, { method: "DELETE" }),
  startDemo: () => call("/demo", { method: "POST" }),
  stopDemo: () => call("/demo", { method: "DELETE" }),
}

export function attachmentUrl(file: { id: string; messageId: string; name: string; mime: string }, inline = false) {
  const query = new URLSearchParams({ id: file.id, name: file.name, mime: file.mime, ...(inline ? { inline: "1" } : {}) })
  return `/api/messages/${file.messageId}/attachment?${query}`
}
