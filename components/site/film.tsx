"use client"

import { useEffect, useRef, useState } from "react"
import { getImageProps, type StaticImageData } from "next/image"
import { PauseIcon, PlayIcon, RotateCcwIcon } from "lucide-react"
import { Button } from "@/components/ui/button"

/** Un cadrage : la vidéo, sa première image et sa dernière. */
export type Shot = { video: string; start: StaticImageData; end: StaticImageData }

const LABELS = { ready: [PlayIcon, "Voir"], playing: [PauseIcon, "Pause"], paused: [PlayIcon, "Reprendre"], ended: [RotateCcwIcon, "Revoir"] } as const

/**
 * Une scène de l'app Mac, jouée une fois quand on la regarde. Elle s'arrête sur sa dernière image.
 * Sans animation, ou sans JavaScript, on voit directement la fin. Au téléphone, un cadrage plus serré la remplace.
 */
export function Film({ large, small, alt, title, children }: { large: Shot; small: Shot; alt: string; /** Dit à voix haute ce que le bouton relance. */ title: string; children: React.ReactNode }) {
  const [moves, setMoves] = useState(false)
  const [status, setStatus] = useState<keyof typeof LABELS>("ready")
  const video = useRef<HTMLVideoElement>(null)

  useEffect(() => {
    const film = video.current
    if (!film || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    setMoves(true)
    // Le film pèse plus d'un mégaoctet : il ne se charge qu'à l'approche.
    const near = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return
      near.disconnect()
      film.preload = "auto"
    }, { rootMargin: "800px 0px" })
    // En mode économie d'énergie, l'iPhone refuse de lancer un film tout seul : le bouton « Voir » reste là.
    const seen = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return
      seen.disconnect()
      film.play().catch(() => {})
    }, { threshold: 0.55 })
    near.observe(film)
    seen.observe(film)
    return () => {
      near.disconnect()
      seen.disconnect()
    }
  }, [])

  const toggle = () => {
    const film = video.current
    if (!film) return
    if (status === "playing") return film.pause()
    film.play().catch(() => {})
  }

  const frame = moves ? "start" : "end"
  const { props: narrow } = getImageProps({ src: small[frame], alt, sizes: "100vw" })
  const { props: wide } = getImageProps({ src: large[frame], alt, sizes: "(min-width: 1280px) 1216px, 100vw" })
  const [Icon, label] = LABELS[status]

  return (
    <figure>
      <div className="relative aspect-[4/5] overflow-hidden rounded-2xl bg-sidebar shadow-2xl shadow-[oklch(0.2_0_0/0.3)] sm:aspect-[16/10]">
        <picture>
          <source media="(max-width: 639px)" srcSet={narrow.srcSet} sizes={narrow.sizes} />
          {/* eslint-disable-next-line @next/next/no-img-element -- `next/image` ne sait pas changer d'image selon la largeur */}
          <img {...wide} alt={alt} className="absolute inset-0 size-full object-cover" />
        </picture>
        <video ref={video} muted playsInline preload="none" disablePictureInPicture aria-hidden tabIndex={-1} className="absolute inset-0 size-full object-cover" onPlay={() => setStatus("playing")} onPause={(e) => setStatus(e.currentTarget.ended ? "ended" : "paused")} onEnded={() => setStatus("ended")}>
          <source media="(max-width: 639px)" src={small.video} type="video/mp4" />
          <source src={large.video} type="video/mp4" />
        </video>
      </div>
      <figcaption className="mt-4 flex flex-col items-start gap-x-10 gap-y-4 sm:mt-5 sm:flex-row sm:justify-between">
        <div className="max-w-[60ch] text-[1.0625rem] text-pretty">{children}</div>
        <Button variant="outline" onClick={toggle} className="h-11 min-w-32 shrink-0 rounded-full bg-background px-5 text-base">
          <Icon aria-hidden className="size-4.5" /> {label}<span className="sr-only"> {title}</span>
        </Button>
      </figcaption>
    </figure>
  )
}
