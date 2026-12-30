"use client"

import { memo, useEffect, useMemo, useRef, useState } from "react"
import { ImageIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { attachmentUrl } from "@/lib/api"
import type { Message } from "@/lib/gmail/types"
import { safeHref } from "@/lib/mail/body"
import { preferences } from "@/lib/store"
import { cn } from "@/lib/utils"

const COLLAPSED = 440

/** Prépare un e-mail étranger : aucun script, liens sûrs, images jointes branchées. */
function prepare(message: Message, images: boolean, origin: string) {
  const doc = new DOMParser().parseFromString(message.html, "text/html")
  doc.querySelectorAll("script,base,meta,link,iframe,object,embed,form>input[type=password]").forEach((n) => n.remove())
  doc.querySelectorAll("a[href],area[href]").forEach((a) => {
    const href = safeHref(a.getAttribute("href") ?? "")
    if (!href) return a.removeAttribute("href")
    a.setAttribute("href", href)
    a.setAttribute("target", "_blank")
    a.setAttribute("rel", "noopener noreferrer")
  })
  let remote = 0
  doc.querySelectorAll("img").forEach((img) => {
    const source = img.getAttribute("src") ?? ""
    if (/^cid:/i.test(source)) {
      const cid = decodeURIComponent(source.slice(4))
      const file = message.attachments.find((a) => a.cid === cid)
      if (file) img.setAttribute("src", attachmentUrl(file, true))
    } else if (/^(https?:)?\/\//i.test(source)) remote++
  })
  const policy = [
    "default-src 'none'",
    `img-src ${origin} data:${images ? " https: http:" : ""}`,
    `style-src 'unsafe-inline'${images ? " https:" : ""}`,
    `font-src data:${images ? " https:" : ""}`,
  ].join("; ")
  const styles = [...doc.head.querySelectorAll("style")].map((s) => s.outerHTML).join("")
  const html = `<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="${policy}"><base href="about:blank" target="_blank"><style>html{overflow:hidden}body{margin:0;padding:16px;background:#fff;color:#1a2036;font:15px/1.5 system-ui,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style>${styles}</head><body style="${doc.body.getAttribute("style")?.replace(/"/g, "'") ?? ""}">${doc.body.innerHTML}</body></html>`
  return { html: html.replace(/src="\/api\//g, `src="${origin}/api/`), remote }
}

export const EmailFrame = memo(function EmailFrame({ message, full = false }: { message: Message; full?: boolean }) {
  const { blockImages } = preferences.use()
  const [showImages, setShowImages] = useState(false)
  const [expanded, setExpanded] = useState(full)
  const [height, setHeight] = useState(0)
  const frame = useRef<HTMLIFrameElement>(null)
  const images = !blockImages || showImages
  const { html, remote } = useMemo(() => prepare(message, images, window.location.origin), [message, images])

  useEffect(() => {
    const element = frame.current
    if (!element) return
    const fit = () => {
      const root = element.contentDocument?.documentElement
      const body = element.contentDocument?.body
      if (!root || !body) return
      // Les newsletters ont une largeur fixe : on les réduit au lieu de couper ou de faire défiler de côté.
      body.style.zoom = "1"
      const zoom = Math.min(1, element.clientWidth / Math.max(body.scrollWidth, root.scrollWidth))
      body.style.zoom = String(zoom)
      setHeight(Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom)))
    }
    // Mesurer pendant l'observation relancerait l'observation : toujours à l'image suivante, une seule fois.
    let planned = 0
    const plan = () => {
      cancelAnimationFrame(planned)
      planned = requestAnimationFrame(fit)
    }
    const onLoad = () => {
      fit()
      const inside = element.contentDocument
      if (!inside) return
      // Seuls ces événements changent la hauteur d'un e-mail sans script.
      void inside.fonts.ready.then(plan)
      inside.addEventListener("toggle", plan, true)
      inside.querySelectorAll("img").forEach((img) => {
        img.addEventListener("load", plan, { once: true })
        img.addEventListener("error", plan, { once: true })
      })
    }
    element.addEventListener("load", onLoad)
    if (element.contentDocument?.readyState === "complete") onLoad()
    let width = element.clientWidth
    const outer = new ResizeObserver(() => {
      if (element.clientWidth === width) return
      width = element.clientWidth
      plan()
    })
    outer.observe(element)
    return () => {
      element.removeEventListener("load", onLoad)
      outer.disconnect()
      cancelAnimationFrame(planned)
    }
  }, [html])

  const cut = !expanded && height > COLLAPSED + 80
  return (
    <div className="overflow-hidden rounded-xl bg-white">
      {remote && !images ? (
        <div className="flex items-center justify-between gap-2 bg-muted py-1 pr-1 pl-3 text-sm text-muted-foreground">
          <span className="flex items-center gap-2"><ImageIcon aria-hidden className="size-4 shrink-0" /> Images bloquées</span>
          <Button variant="ghost" className="h-11 mouse:h-8" onClick={() => setShowImages(true)}>Afficher</Button>
        </div>
      ) : null}
      <div className={cn("relative", cut && "overflow-hidden")} style={cut ? { height: COLLAPSED } : undefined}>
        <iframe
          ref={frame}
          title={`E-mail : ${message.subject || "sans objet"}`}
          srcDoc={html}
          sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox"
          referrerPolicy="no-referrer"
          className={cn("block w-full border-0 bg-white transition-opacity duration-200 [color-scheme:light]", height ? "opacity-100" : "opacity-0")}
          style={{ height: height || 160 }}
        />
        {cut ? <div aria-hidden className="pointer-events-none absolute inset-x-0 bottom-0 h-20 bg-gradient-to-t from-white to-transparent" /> : null}
      </div>
      {cut || (expanded && !full && height > COLLAPSED + 80) ? (
        <Button
          variant="ghost"
          aria-expanded={expanded}
          onClick={() => setExpanded(!expanded)}
          className="h-11 w-full rounded-none bg-white font-semibold text-[oklch(0.36_0.12_264)] hover:bg-[oklch(0.96_0.01_260)] hover:text-[oklch(0.36_0.12_264)] aria-expanded:bg-white aria-expanded:text-[oklch(0.36_0.12_264)] mouse:h-10 dark:hover:bg-[oklch(0.96_0.01_260)]"
        >
          {expanded ? "Réduire" : "Afficher en entier"}
        </Button>
      ) : null}
    </div>
  )
})
