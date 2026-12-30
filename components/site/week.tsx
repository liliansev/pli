"use client"

import { useEffect, useRef, useState } from "react"
import { cn } from "@/lib/utils"

/** Une semaine d'exemple : réponses envoyées, discussions réglées. */
const DAYS: [string, number, number][] = [["L", 4, 14], ["M", 6, 11], ["M", 3, 9], ["J", 7, 16], ["V", 5, 12], ["S", 0, 2], ["D", 0, 0]]
const TOP = Math.max(...DAYS.flatMap(([, replies, settled]) => [replies, settled]))
const total = (index: 1 | 2) => DAYS.reduce((sum, day) => sum + day[index], 0)

/** « Ta semaine », comme dans les statistiques d’Aujourd’hui. Les barres poussent une fois, quand on les regarde ; sans animation, elles sont déjà là. */
export function Week() {
  const [grown, setGrown] = useState(true)
  const box = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!box.current || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    setGrown(false)
    const observer = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return
      observer.disconnect()
      setGrown(true)
    }, { threshold: 0.6 })
    observer.observe(box.current)
    return () => observer.disconnect()
  }, [])

  return (
    <div ref={box} className="flex flex-col justify-between gap-8 rounded-[1.75rem] bg-mine p-5 text-mine-foreground sm:p-7">
      <div aria-hidden className="flex flex-1 flex-col justify-center select-none">
        <div className="rounded-[1.25rem] bg-background p-5 text-foreground shadow-bubble sm:p-6">
          <p className="font-semibold">Ta semaine</p>
          <p className="mt-1 flex flex-wrap items-baseline gap-x-5 text-muted-foreground">
            <span className="flex items-baseline gap-2"><Dot className="bg-signal" /><b className="font-display text-3xl font-extrabold tracking-tight text-foreground tabular-nums">{total(1)}</b> réponses</span>
            <span className="flex items-baseline gap-2"><Dot className="bg-sidebar" /><b className="font-display text-3xl font-extrabold tracking-tight text-foreground tabular-nums">{total(2)}</b> réglées</span>
          </p>
          <ol className="mt-5 grid grid-cols-7 gap-2 text-center text-sm text-muted-foreground">
            {DAYS.map(([day, replies, settled], i) => (
              <li key={i}>
                <span className="flex h-28 items-end justify-center gap-1">
                  <Bar value={replies} grown={grown} delay={i * 70} className="bg-signal" />
                  <Bar value={settled} grown={grown} delay={i * 70 + 40} className="bg-sidebar" />
                </span>
                <span className="mt-2 block font-medium">{day}</span>
              </li>
            ))}
          </ol>
          <p className="mt-4 font-semibold">6 réponses de plus que la semaine dernière</p>
        </div>
      </div>

      <div>
        <h4 className="font-display text-2xl font-extrabold tracking-tight">Seulement les bonnes nouvelles</h4>
        <p className="mt-1.5 max-w-[56ch] text-[1.0625rem] text-pretty">Pli compte ce que tu règles, sur ton Mac. Il ne compare à la semaine d&apos;avant que quand c&apos;est mieux. Et si les chiffres ne t&apos;amusent pas, un réglage les cache.</p>
      </div>
    </div>
  )
}

const Dot = ({ className }: { className: string }) => <span className={cn("size-3 rounded-[4px]", className)} />

function Bar({ value, grown, delay, className }: { value: number; grown: boolean; delay: number; className: string }) {
  return <span style={{ height: value ? `${(100 * value) / TOP}%` : "4px", transitionDelay: grown ? `${delay}ms` : "0ms" }} className={cn("w-2.5 origin-bottom rounded-[4px] sm:w-3.5", value ? className : "bg-secondary", grown ? "motion-safe:transition-transform motion-safe:duration-500 motion-safe:ease-out" : "scale-y-0")} />
}
