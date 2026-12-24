"use client"

import { useEffect } from "react"

/**
 * Sur iPhone, le clavier recouvre la page sans la rétrécir : Safari fait alors glisser tout l'écran
 * et l'en-tête disparaît. On donne à l'app la hauteur réellement visible, et elle reste en place.
 */
export function useVisibleHeight() {
  useEffect(() => {
    const seen = window.visualViewport
    if (!seen || !window.matchMedia("(pointer: coarse)").matches) return
    const root = document.documentElement
    const fit = () => {
      // `innerHeight` suit parfois le clavier, `clientHeight` jamais. Un zoom à deux doigts réduit aussi la zone visible : là, on ne touche à rien.
      const covered = seen.scale < 1.05 && root.clientHeight - seen.height > 120
      if (covered) {
        root.style.setProperty("--app-height", `${Math.round(seen.height)}px`)
        root.dataset.keyboard = "open"
        window.scrollTo(0, 0)
      } else {
        root.style.removeProperty("--app-height")
        delete root.dataset.keyboard
      }
    }
    seen.addEventListener("resize", fit)
    seen.addEventListener("scroll", fit)
    return () => {
      seen.removeEventListener("resize", fit)
      seen.removeEventListener("scroll", fit)
      root.style.removeProperty("--app-height")
      delete root.dataset.keyboard
    }
  }, [])
}
