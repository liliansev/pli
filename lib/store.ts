import { useSyncExternalStore } from "react"

/** Petit magasin partagé entre composants, gardé dans le navigateur si une clé est donnée. */
export function createStore<T>(initial: T, storageKey?: string, { shared = false }: { /** Suivre ce que les autres onglets enregistrent. */ shared?: boolean } = {}) {
  let value = initial
  let loaded = !storageKey
  const listeners = new Set<() => void>()

  let watching = false
  const load = () => {
    if (loaded || typeof window === "undefined" || !storageKey) return
    loaded = true
    if (shared && !watching) {
      watching = true
      window.addEventListener("storage", (event) => {
        if (event.key !== storageKey) return
        value = initial
        loaded = false
        listeners.forEach((listener) => listener())
      })
    }
    try {
      const saved = window.localStorage.getItem(storageKey)
      if (saved) value = { ...initial, ...(JSON.parse(saved) as T) }
    } catch {
      // Stockage indisponible (navigation privée) : on garde les valeurs par défaut.
    }
  }

  const get = () => {
    load()
    return value
  }
  const set = (update: T | ((previous: T) => T)) => {
    value = typeof update === "function" ? (update as (previous: T) => T)(get()) : update
    if (storageKey) {
      try {
        window.localStorage.setItem(storageKey, JSON.stringify(value))
      } catch {
        // Idem : la valeur vit le temps de la page.
      }
    }
    listeners.forEach((listener) => listener())
  }
  const subscribe = (listener: () => void) => {
    listeners.add(listener)
    return () => listeners.delete(listener)
  }
  return { get, set, use: () => useSyncExternalStore(subscribe, get, () => initial) }
}

export type Density = "comfort" | "compact" | "zen"

export const preferences = createStore(
  {
    density: "comfort" as Density,
    grouping: "person" as "person" | "subject",
    enterSends: true,
    undoSeconds: 5,
    blockImages: false,
    signReplies: false,
    notifications: false,
  },
  "pli:preferences",
)

/** Textes commencés mais pas envoyés, par discussion. */
export const unsent = createStore<Record<string, string>>({}, "pli:unsent")
