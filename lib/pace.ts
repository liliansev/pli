import { createStore } from "@/lib/store"

/*
 * Gmail accorde 6 000 unités par minute et par personne, et chaque lecture en coûte.
 * On compte ce qu'on dépense pour attendre un peu de soi-même plutôt que de se faire refuser.
 */
const WINDOW = 60_000
const CEILING = { action: 5800, reading: 5200, background: 4000 }
export type Priority = keyof typeof CEILING

let spent: { at: number; units: number }[] = []
let pausedUntil = 0
let waiting = 0

/** Vrai quand la suite se fait vraiment attendre : l'écran le dit au lieu de sembler bloqué. */
export const slowed = createStore(false)

let free = false

/** La démo ne parle pas à Gmail : elle n'a pas de quota. */
export function resetPace(unlimited = false) {
  free = unlimited
  spent = []
  pausedUntil = 0
}

/** Gmail a refusé malgré tout (autre onglet, autre app) : on souffle avant de reprendre. */
export function coolDown(attempt: number) {
  pausedUntil = Math.max(pausedUntil, Date.now() + Math.min(5000 * 2 ** attempt, 30_000))
}

/** Temps à patienter avant de pouvoir dépenser ces unités. */
function delayFor(units: number, priority: Priority) {
  const now = Date.now()
  spent = spent.filter((s) => s.at > now - WINDOW)
  let total = spent.reduce((sum, s) => sum + s.units, 0) + units
  let ready = now
  for (const s of spent) {
    if (total <= CEILING[priority]) break
    total -= s.units
    ready = s.at + WINDOW
  }
  return Math.max(ready, pausedUntil) - now
}

export function pause(ms: number, signal?: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const stop = () => {
      clearTimeout(timer)
      reject(signal?.reason)
    }
    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", stop)
      resolve()
    }, ms)
    if (signal?.aborted) stop()
    else signal?.addEventListener("abort", stop, { once: true })
  })
}

export async function reserve(units: number, priority: Priority, signal?: AbortSignal) {
  signal?.throwIfAborted()
  if (free) return
  let delay = delayFor(units, priority)
  if (delay > 0) {
    waiting++
    if (delay > 1500) slowed.set(true)
    try {
      while (delay > 0) {
        await pause(Math.min(delay + 50, 2000), signal)
        delay = delayFor(units, priority)
      }
    } finally {
      if (--waiting === 0) slowed.set(false)
    }
  }
  spent.push({ at: Date.now(), units })
}
