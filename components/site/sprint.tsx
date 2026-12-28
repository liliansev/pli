"use client"

import { useEffect, useRef, useState } from "react"
import { CheckIcon, RotateCcwIcon, TimerIcon } from "lucide-react"
import { MailAvatar } from "@/components/mail/avatar"
import { glued } from "@/components/site/exchange"
import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"

/** En secondes : deux minutes au départ, et ce qu'il en reste quand la réponse est partie. */
const START = 120
const END = 48
const LASTS = 3600
const SOFIA = [{ name: "Sofia Nunes", email: "sofia@atelier-nunes.example" }]

const clock = (seconds: number) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`

/** Le compteur de deux minutes. Il se joue une fois quand on le regarde, puis reste sur la fin. Sans animation, ou sans JavaScript, on voit directement la fin. */
export function Sprint() {
  const [left, setLeft] = useState(END)
  const box = useRef<HTMLDivElement>(null)
  const frame = useRef(0)

  const play = () => {
    cancelAnimationFrame(frame.current)
    const since = performance.now()
    const step = (now: number) => {
      const done = Math.min(1, Math.max(0, now - since) / LASTS)
      setLeft(START - (START - END) * done)
      if (done < 1) frame.current = requestAnimationFrame(step)
    }
    frame.current = requestAnimationFrame(step)
  }

  useEffect(() => {
    if (!box.current || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    setLeft(START)
    let timer: ReturnType<typeof setTimeout> | undefined
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return
        observer.disconnect()
        timer = setTimeout(play, 500)
      },
      { threshold: 0.6 },
    )
    observer.observe(box.current)
    return () => {
      observer.disconnect()
      clearTimeout(timer)
      cancelAnimationFrame(frame.current)
    }
  }, [])

  const settled = left <= END
  const answered = left < 78

  return (
    <div ref={box} className="relative flex flex-col justify-between gap-8 rounded-[1.75rem] bg-sidebar p-5 text-sidebar-foreground sm:p-7">
      <Button variant="ghost" onClick={play} className="absolute top-3 right-3 z-10 h-11 rounded-full px-4 text-[0.9375rem] text-sidebar-foreground hover:bg-sidebar-accent hover:text-sidebar-accent-foreground motion-reduce:hidden sm:top-4 sm:right-4">
        <RotateCcwIcon aria-hidden className="size-4" /> Revoir<span className="sr-only"> le compteur de deux minutes</span>
      </Button>

      <div aria-hidden className="flex flex-1 flex-col justify-center gap-2.5 pt-10 select-none">
        <div className="mb-5 flex flex-col items-center gap-4">
          <span className="relative grid size-32 place-items-center">
            <svg viewBox="0 0 100 100" fill="none" strokeWidth="4" className="absolute inset-0 -rotate-90">
              <circle cx="50" cy="50" r="47" className="stroke-sidebar-accent" />
              <circle cx="50" cy="50" r="47" pathLength="1" strokeLinecap="round" strokeDasharray={`${left / START} 1`} className="stroke-signal" />
            </svg>
            <MailAvatar kind="person" people={SOFIA} className="size-24 text-3xl" />
          </span>
          <p className={cn("flex h-10 items-center gap-2 rounded-full px-4 font-semibold tabular-nums transition-colors", settled ? "bg-signal text-signal-foreground" : "bg-sidebar-accent text-sidebar-accent-foreground")}>
            {settled ? <><CheckIcon className="size-4.5" /> Réglé en 1 min 12</> : <><TimerIcon className="size-4.5" /> {clock(left)}</>}
          </p>
        </div>
        <p className="w-fit max-w-[88%] rounded-[1.25rem] bg-bubble px-4 py-2.5 text-bubble-foreground">Vous êtes libre mardi à 10 h&nbsp;?</p>
        <p className={cn("w-fit max-w-[88%] self-end rounded-[1.25rem] bg-mine px-4 py-2.5 text-mine-foreground motion-safe:transition motion-safe:duration-300", !answered && "translate-y-2 opacity-0")}>Oui, mardi 10 h, c&apos;est noté.</p>
      </div>

      <div>
        <h4 className="font-display text-2xl font-extrabold tracking-tight text-sidebar-accent-foreground">Deux minutes, et c&apos;est réglé</h4>
        <p className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">{glued("Pendant le tri, lance le compteur : un anneau se vide autour de l'avatar. Réglé à temps, Pli te le dit. Sinon rien ne sonne : tu prends deux minutes de plus, ou tu le gardes pour plus tard.")}</p>
      </div>
    </div>
  )
}
