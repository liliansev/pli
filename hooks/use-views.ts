"use client"

import { useMemo } from "react"
import type { Me } from "@/lib/gmail/types"
import { hash } from "@/lib/hash"
import { createStore } from "@/lib/store"
import { savedViewSchema, type SavedView } from "@/lib/validations/views"

/** Les vues de chaque compte, dans ce navigateur : Pli n'a pas de base de données où les ranger. */
const shelf = createStore<Record<string, unknown>>({}, "pli:views", { shared: true })

const read = (raw: unknown): SavedView[] =>
  Array.isArray(raw) ? raw.flatMap((item) => savedViewSchema.safeParse(item).data ?? []) : []

export function useViews(me: Me) {
  // L'adresse n'est pas écrite en clair dans le navigateur.
  const owner = me.demo ? "demo" : hash(me.email).toString(36)
  const raw = shelf.use()[owner]
  const views = useMemo(() => read(raw), [raw])
  const change = useMemo(() => {
    const update = (edit: (views: SavedView[]) => SavedView[]) => shelf.set((all) => ({ ...all, [owner]: edit(read(all[owner])) }))
    return {
      /** Crée la vue, ou remplace celle qui porte cet identifiant. */
      save(input: Omit<SavedView, "id"> & { id?: string }) {
        const view = savedViewSchema.parse({ ...input, id: input.id ?? `vue-${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}` })
        update((all) => (all.some((v) => v.id === view.id) ? all.map((v) => (v.id === view.id ? view : v)) : [...all, view]))
        return view
      },
      remove(id: string) {
        const before = read(shelf.get()[owner])
        update((all) => all.filter((v) => v.id !== id))
        /** Remet la vue à sa place. */
        return () => update(() => before)
      },
    }
  }, [owner])
  return { views, ...change }
}
