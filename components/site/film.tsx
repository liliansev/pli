"use client"

import { useEffect, useRef, useState } from "react"
import { getImageProps, type StaticImageData } from "next/image"
import { PauseIcon, PlayIcon, RotateCcwIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"

const WIDE = "(min-width: 1280px) 1216px, 100vw"
const PHONE = "(max-width: 639px)"
const STILL = "(prefers-reduced-motion: reduce)"

/** Un cadrage : la vidéo, sa première image et sa dernière. */
export type Shot = { video: string; start: StaticImageData; end: StaticImageData }

const LABELS = { ready: [PlayIcon, "Voir"], playing: [PauseIcon, "Pause"], paused: [PlayIcon, "Reprendre"], ended: [RotateCcwIcon, "Revoir"] } as const

/**
 * Une scène de l'app Mac, jouée une fois quand on la regarde. Elle s'arrête sur sa dernière image.
 * Si les animations sont coupées, on voit directement la fin. Au téléphone, un cadrage plus serré la remplace.
 */
export function Film({ large, small, alt, title, lead, brief, children }: { large: Shot; small: Shot; alt: string; /** Dit à voix haute ce que le bouton relance. */ title: string; /** En haut de page : l'image arrive en premier, et la légende se pose sous la fenêtre sans la pousser. */ lead?: boolean; /** Légende courte : elle tient à côté du bouton, même au téléphone. */ brief?: boolean; children: React.ReactNode }) {
  const [status, setStatus] = useState<keyof typeof LABELS>("ready")
  const video = useRef<HTMLVideoElement>(null)

  useEffect(() => {
    const film = video.current
    if (!film || window.matchMedia(STILL).matches) return
    // Le film pèse plus d'un mégaoctet : il ne se charge qu'à l'approche.
    const near = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return
      near.disconnect()
      film.preload = "auto"
    }, { rootMargin: "800px 0px" })
    // En mode économie d'énergie, l'iPhone refuse de lancer un film tout seul : le bouton « Voir » reste là.
    // L'action se passe souvent en bas de la fenêtre : on attend qu'elle soit presque entière, ou qu'elle remplisse un petit écran.
    const seen = new IntersectionObserver(([entry]) => {
      if (entry.intersectionRatio < 0.8 && entry.intersectionRect.height < window.innerHeight * 0.85) return
      seen.disconnect()
      film.play().catch(() => {})
    }, { threshold: [0.5, 0.6, 0.7, 0.8, 0.9] })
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

  const image = (src: StaticImageData, sizes: string) => getImageProps({ src, alt, sizes, priority: lead }).props
  const narrow = { start: image(small.start, "100vw"), end: image(small.end, "100vw") }
  const wide = { start: image(large.start, WIDE), end: image(large.end, WIDE) }
  const [Icon, label] = LABELS[status]

  return (
    <figure className="relative">
      <div className="relative aspect-[4/5] overflow-hidden rounded-2xl bg-sidebar shadow-2xl shadow-[oklch(0.2_0_0/0.3)] sm:aspect-[16/10]">
        <picture>
          <source media={`${PHONE} and ${STILL}`} srcSet={narrow.end.srcSet} sizes={narrow.end.sizes} />
          <source media={STILL} srcSet={wide.end.srcSet} sizes={wide.end.sizes} />
          <source media={PHONE} srcSet={narrow.start.srcSet} sizes={narrow.start.sizes} />
          {/* eslint-disable-next-line @next/next/no-img-element -- `next/image` ne sait pas changer d'image selon la largeur */}
          <img {...wide.start} alt={alt} className="absolute inset-0 size-full object-cover" />
        </picture>
        <video ref={video} muted playsInline preload="none" disablePictureInPicture aria-hidden tabIndex={-1} className="absolute inset-0 size-full object-cover" onPlay={() => setStatus("playing")} onPause={(e) => setStatus(e.currentTarget.ended ? "ended" : "paused")} onEnded={() => setStatus("ended")}>
          <source media={PHONE} src={small.video} type="video/mp4" />
          <source src={large.video} type="video/mp4" />
        </video>
      </div>
      <figcaption className={cn("mt-4 flex gap-x-10 gap-y-4 sm:mt-5 sm:flex-row sm:items-start sm:justify-between", brief ? "items-center justify-between gap-x-5" : "flex-col items-start", lead && "absolute inset-x-0 top-full")}>
        <div className="max-w-[60ch] text-[1.0625rem] text-pretty">{children}</div>
        <Button variant="outline" onClick={toggle} className="h-11 min-w-32 shrink-0 rounded-full bg-background px-5 text-base">
          <Icon aria-hidden className="size-4.5" /> {label}<span className="sr-only"> {title}</span>
        </Button>
      </figcaption>
    </figure>
  )
}
