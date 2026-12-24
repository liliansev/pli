import { api, ApiError, type ThreadPage } from "@/lib/api"
import type { Me, Message, Thread, ThreadSummary } from "@/lib/gmail/types"
import { unsent } from "@/lib/store"
import { coolDown, resetPace, type Priority } from "@/lib/pace"

/*
 * Copie locale des messages déjà lus, dans le navigateur de la personne et nulle part ailleurs.
 * Un message ne change jamais une fois reçu, un fil porte un numéro de version : on ne redemande
 * à Gmail que ce qui est inconnu ou modifié. Tout est effacé à la déconnexion.
 */
type Shelves = { summaries: ThreadSummary; messages: Message }
type Shelf = keyof Shelves

const NAME = "pli"
/** À augmenter quand la forme des messages change : l'ancienne copie est jetée. */
const VERSION = 1
const OWNER = "pli:owner"
const MOST: Record<Shelf, number> = { summaries: 8000, messages: 3000 }

const memory: { [S in Shelf]: Map<string, Shelves[S]> } = { summaries: new Map(), messages: new Map() }
let owner = ""
let database: Promise<IDBDatabase | null> = Promise.resolve(null)

const settled = <T>(request: IDBRequest<T>) =>
  new Promise<T>((resolve, reject) => {
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })

async function connect(): Promise<IDBDatabase | null> {
  try {
    const request = indexedDB.open(NAME, VERSION)
    request.onupgradeneeded = () => {
      const db = request.result
      for (const shelf of [...db.objectStoreNames]) db.deleteObjectStore(shelf)
      for (const shelf of Object.keys(MOST)) db.createObjectStore(shelf, { keyPath: "id" })
    }
    const db = await settled(request)
    // Une déconnexion dans un autre onglet doit pouvoir tout effacer.
    db.onversionchange = () => db.close()
    const shelves = Object.entries(MOST) as [Shelf, number][]
    for (const [shelf, most] of shelves) {
      const store = db.transaction(shelf, "readwrite").objectStore(shelf)
      if ((await settled(store.count())) > most) store.clear()
    }
    return db
  } catch (error) {
    console.warn("Copie locale indisponible, les messages seront relus chez Gmail", error)
    return null
  }
}

function forget() {
  memory.summaries.clear()
  memory.messages.clear()
  resetPace()
}

const erase = () =>
  new Promise<void>((resolve) => {
    if (typeof indexedDB === "undefined") return resolve()
    const request = indexedDB.deleteDatabase(NAME)
    request.onsuccess = request.onerror = request.onblocked = () => resolve()
  })

/** À appeler dès qu'on sait qui est connecté : une copie n'est jamais montrée à quelqu'un d'autre. */
export async function openLibrary(me: Me) {
  const id = me.demo ? "demo" : me.email
  if (owner === id) return
  forget()
  owner = id
  if (me.demo) {
    resetPace(true)
    database = Promise.resolve(null)
    return
  }
  try {
    if (localStorage.getItem(OWNER) !== id) {
      unsent.set({})
      await erase()
    }
    localStorage.setItem(OWNER, id)
    database = connect()
  } catch {
    database = Promise.resolve(null)
  }
}

export async function closeLibrary() {
  ;(await database)?.close()
  database = Promise.resolve(null)
  owner = ""
  forget()
  unsent.set({})
  await erase()
  try {
    localStorage.removeItem(OWNER)
  } catch {
    // Stockage indisponible : il n'y avait rien à effacer.
  }
}

async function take<S extends Shelf>(shelf: S, ids: string[]): Promise<Map<string, Shelves[S]>> {
  const known = memory[shelf] as Map<string, Shelves[S]>
  const absent = ids.filter((id) => !known.has(id))
  const db = absent.length ? await database : null
  if (db) {
    try {
      const store = db.transaction(shelf, "readonly").objectStore(shelf)
      const found = await Promise.all(absent.map((id) => settled(store.get(id) as IDBRequest<Shelves[S] | undefined>)))
      for (const item of found) if (item && !known.has(item.id)) known.set(item.id, item)
    } catch (error) {
      console.warn("Lecture de la copie locale impossible", error)
    }
  }
  return new Map(ids.flatMap((id) => (known.has(id) ? [[id, known.get(id) as Shelves[S]] as const] : [])))
}

function keep<S extends Shelf>(shelf: S, items: Shelves[S][]) {
  const known = memory[shelf] as Map<string, Shelves[S]>
  for (const item of items) known.set(item.id, item)
  void database.then((db) => {
    if (!db || !items.length) return
    const store = db.transaction(shelf, "readwrite").objectStore(shelf)
    for (const item of items) store.put(item)
  }).catch((error: unknown) => console.warn("Écriture de la copie locale impossible", error))
}

type Options = { priority?: Priority; signal?: AbortSignal }

/** Redemande ce que Gmail n'a pas voulu donner d'un coup, en lui laissant le temps. */
async function untilComplete<T extends { missing: string[] }>(ids: string[], read: (ids: string[]) => Promise<T>, receive: (result: T) => void) {
  let left = ids
  for (let attempt = 0; left.length; attempt++) {
    const result = await read(left)
    receive(result)
    left = result.missing
    if (!left.length) return
    if (attempt === 5) throw new ApiError(429, "Gmail limite le nombre de lectures. Réessaie dans une minute.")
    coolDown(attempt)
  }
}

const BATCH = 25

/** Résumés à jour, demandés à Gmail. Les fils supprimés manquent simplement à l'appel. */
export async function loadSummaries(ids: string[], options: Options = {}): Promise<ThreadSummary[]> {
  const threads: ThreadSummary[] = []
  for (let i = 0; i < ids.length; i += BATCH) {
    await untilComplete(ids.slice(i, i + BATCH), (left) => api.summaries(left, options), (result) => {
      keep("summaries", result.threads)
      threads.push(...result.threads)
    })
  }
  return threads
}

export async function loadPage(params: { label?: string; q?: string; pageToken?: string; max?: number }, options: Options = {}): Promise<ThreadPage> {
  const page = await api.threads(params, options)
  const known = await take("summaries", page.threads.map((t) => t.id))
  const outdated = page.threads.filter((t) => !t.historyId || known.get(t.id)?.historyId !== t.historyId).map((t) => t.id)
  const fresh = new Map((await loadSummaries(outdated, options)).map((t) => [t.id, t]))
  const stale = new Set(outdated)
  return {
    threads: page.threads.flatMap((t) => (stale.has(t.id) ? fresh.get(t.id) : known.get(t.id)) ?? []),
    nextPageToken: page.nextPageToken,
  }
}

/** Un seul message, pour montrer le passage trouvé par une recherche. */
export async function loadMessage(id: string, options: Options = {}): Promise<Message | null> {
  const known = (await take("messages", [id])).get(id)
  if (known) return known
  let found: Message | null = null
  await untilComplete([id], (left) => api.messages(left, options), ({ messages }) => {
    keep("messages", messages)
    found = messages[0] ?? null
  })
  return found
}

/** Relire un fil entier coûte autant que deux messages seuls. */
const FEW = 2

/** Un fil avec le contenu de ses messages ; seuls ceux jamais lus sont demandés. */
export async function loadThread(id: string, options: Options = {}): Promise<Thread> {
  const summary = (await take("summaries", [id])).get(id) ?? (await loadSummaries([id], options))[0]
  if (!summary) throw new ApiError(404, "Cet échange n'existe plus dans Gmail.")
  const ids = summary.messages.map((m) => m.id)
  const known = await take("messages", ids)
  const missing = ids.filter((m) => !known.has(m))
  const receive = (messages: Message[]) => {
    keep("messages", messages)
    for (const message of messages) known.set(message.id, message)
  }
  if (missing.length > FEW) receive((await api.thread(id, options)).messages)
  else if (missing.length) await untilComplete(missing, (left) => api.messages(left, options), (result) => receive(result.messages))
  return {
    id,
    historyId: summary.historyId,
    // Le contenu ne bouge pas, les libellés si : ceux du résumé font foi.
    messages: summary.messages.flatMap((meta) => {
      const message = known.get(meta.id)
      return message ? [{ ...message, ...meta }] : []
    }),
  }
}
