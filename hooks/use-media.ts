"use client"

import { useCallback, useSyncExternalStore } from "react"

export function useMedia(query: string) {
  const subscribe = useCallback(
    (listener: () => void) => {
      const media = window.matchMedia(query)
      media.addEventListener("change", listener)
      return () => media.removeEventListener("change", listener)
    },
    [query],
  )
  return useSyncExternalStore(subscribe, () => window.matchMedia(query).matches, () => false)
}

/** Une seule colonne à la fois : téléphone, debout ou couché. Même condition que la variante `solo` de globals.css. */
export const SOLO = "(width < 48rem) or ((width < 64rem) and (height < 30rem))"
export const useIsMobile = () => useMedia(SOLO)
export const useTouch = () => useMedia("(pointer: coarse)")
