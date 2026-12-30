"use client"

import { useRef } from "react"

type Options = {
  /** Distance qui déclenche l'action. */
  threshold?: number
  left?: () => void
  right?: () => void
}

/**
 * Glissement horizontal au doigt. L'élément suit le doigt sans re-rendu React,
 * et le geste laisse la main au défilement dès que le mouvement est vertical.
 */
export function useSwipe<E extends HTMLElement>({ threshold = 84, left, right }: Options) {
  const ref = useRef<E>(null)
  const start = useRef<{ x: number; y: number; id: number; locked: boolean } | null>(null)
  const offset = useRef(0)
  const swiped = useRef(false)

  const paint = (x: number, animate: boolean) => {
    const element = ref.current
    if (!element) return
    offset.current = x
    element.style.transition = animate ? "transform 220ms cubic-bezier(0.22,1,0.36,1)" : "none"
    element.style.transform = x ? `translate3d(${x}px,0,0)` : ""
    const parent = element.parentElement
    if (!parent) return
    parent.dataset.swipe = x < 0 ? "left" : x > 0 ? "right" : ""
    parent.dataset.armed = String(Math.abs(x) >= threshold)
  }

  const end = () => {
    if (!start.current) return
    const { locked } = start.current
    start.current = null
    const x = offset.current
    if (!locked) return
    paint(0, true)
    if (x <= -threshold) left?.()
    else if (x >= threshold) right?.()
  }

  return {
    ref,
    handlers: {
      onPointerDown(event: React.PointerEvent) {
        swiped.current = false
        if (event.pointerType !== "touch") return
        start.current = { x: event.clientX, y: event.clientY, id: event.pointerId, locked: false }
      },
      onPointerMove(event: React.PointerEvent) {
        const from = start.current
        if (!from || from.id !== event.pointerId) return
        // Le menu de l'appui long est ouvert : le doigt ne glisse plus rien dessous.
        if (event.currentTarget.getAttribute("data-state") === "open") return void (start.current = null)
        const x = event.clientX - from.x
        const y = event.clientY - from.y
        if (!from.locked) {
          if (Math.abs(y) > 10 && Math.abs(y) > Math.abs(x)) start.current = null
          else if (Math.abs(x) > 12) {
            from.locked = true
            swiped.current = true
            event.currentTarget.setPointerCapture(event.pointerId)
          }
          return
        }
        if ((x < 0 && !left) || (x > 0 && !right)) return paint(0, false)
        // Résistance au-delà du seuil : on sent que l'action est armée.
        const limit = threshold * 1.15
        paint(Math.sign(x) * (Math.abs(x) > limit ? limit + (Math.abs(x) - limit) * 0.25 : Math.abs(x)), false)
      },
      onPointerUp: end,
      onPointerCancel: end,
      /** Un glissement ne doit pas compter comme un appui. */
      onClickCapture(event: React.MouseEvent) {
        if (!swiped.current) return
        swiped.current = false
        event.preventDefault()
        event.stopPropagation()
      },
    },
  }
}
