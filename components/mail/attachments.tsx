"use client"

import { useState } from "react"
import { DownloadIcon, ImageOffIcon, FileArchiveIcon, FileIcon, FileSpreadsheetIcon, FileTextIcon, CalendarIcon, MusicIcon, VideoIcon, type LucideIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Skeleton } from "@/components/ui/skeleton"
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"
import { attachmentUrl } from "@/lib/api"
import type { Attachment } from "@/lib/gmail/types"
import { formatSize } from "@/lib/mail/format"
import { cn } from "@/lib/utils"

const iconOf = (mime: string, name: string): LucideIcon => {
  if (/pdf|word|text\/plain|opendocument\.text/.test(mime)) return FileTextIcon
  if (/sheet|excel|csv/.test(mime)) return FileSpreadsheetIcon
  if (/zip|compressed|tar/.test(mime)) return FileArchiveIcon
  if (/calendar/.test(mime) || name.endsWith(".ics")) return CalendarIcon
  if (mime.startsWith("audio/")) return MusicIcon
  if (mime.startsWith("video/")) return VideoIcon
  return FileIcon
}

export const isPicture = (file: { mime: string }) => /^image\/(jpe?g|png|gif|webp|avif)$/.test(file.mime)

export function FileRow({ file, className }: { file: Attachment; className?: string }) {
  const Icon = iconOf(file.mime, file.name)
  return (
    <a
      href={attachmentUrl(file)}
      download={file.name}
      className={cn("group/file flex min-h-14 items-center gap-3 rounded-xl bg-current/6 p-2 pr-3 transition-colors hover:bg-current/10", className)}
    >
      <span className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-primary text-primary-foreground dark:bg-current/12 dark:text-current"><Icon aria-hidden className="size-5" /></span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-sm font-medium">{file.name}</span>
        <span className="block text-xs opacity-75">{formatSize(file.size)}</span>
      </span>
      <DownloadIcon aria-label="Télécharger" className="size-4.5 shrink-0 opacity-70" />
    </a>
  )
}

/** Une photo de la discussion : place réservée dès le départ, et un échec se voit et se rattrape. */
function Picture({ file, wide, onOpen }: { file: Attachment; wide: boolean; onOpen: () => void }) {
  const [state, setState] = useState<"loading" | "ready" | "failed">("loading")
  const [attempt, setAttempt] = useState(0)
  const failed = state === "failed"
  return (
    <button
      type="button"
      onClick={() => {
        if (!failed) return onOpen()
        setState("loading")
        setAttempt((n) => n + 1)
      }}
      aria-label={failed ? `Recharger ${file.name}` : `Agrandir ${file.name}`}
      className={cn("relative aspect-[4/3] overflow-hidden bg-muted text-muted-foreground focus-visible:-outline-offset-2", wide && "col-span-2")}
    >
      {state === "loading" ? <Skeleton aria-hidden className="absolute inset-0 rounded-none bg-foreground/10" /> : null}
      {failed ? (
        <span className="absolute inset-0 flex flex-col items-center justify-center gap-1 px-3 text-center text-sm">
          <ImageOffIcon aria-hidden className="size-5" />
          Photo non chargée
          <span className="font-semibold text-foreground">Réessayer</span>
        </span>
      ) : (
        // eslint-disable-next-line @next/next/no-img-element -- pièce jointe privée servie par notre route
        <img
          key={attempt}
          ref={(img) => {
            if (img?.complete && img.naturalWidth) setState("ready")
          }}
          src={attachmentUrl(file, true)}
          alt={file.name}
          loading="lazy"
          onLoad={() => setState("ready")}
          onError={() => setState("failed")}
          className={cn("size-full object-cover transition-opacity duration-200", state === "loading" && "opacity-0")}
        />
      )}
    </button>
  )
}

export function Pictures({ files, className }: { files: Attachment[]; className?: string }) {
  const [shown, setShown] = useState<Attachment | null>(null)
  return (
    <>
      <div className={cn("grid gap-1 overflow-hidden rounded-xl", files.length > 1 && "grid-cols-2", className)}>
        {files.map((file, i) => (
          <Picture key={file.id} file={file} wide={files.length > 1 && files.length % 2 === 1 && i === 0} onOpen={() => setShown(file)} />
        ))}
      </div>
      <Dialog open={Boolean(shown)} onOpenChange={(open) => !open && setShown(null)}>
        <DialogContent aria-describedby={undefined} className="max-w-[min(100vw-1rem,72rem)] gap-3 p-3 sm:max-w-[min(100vw-3rem-env(safe-area-inset-left)-env(safe-area-inset-right),72rem)]">
          <DialogTitle className="truncate py-2 pr-12 pl-1 leading-normal">{shown?.name}</DialogTitle>
          {shown ? (
            <>
              {/* eslint-disable-next-line @next/next/no-img-element -- idem */}
              <img src={attachmentUrl(shown, true)} alt={shown.name} className="max-h-[min(72dvh,calc(100dvh-11rem))] w-full rounded-lg object-contain" />
              <Button asChild variant="outline" size="touch" className="justify-self-end">
                <a href={attachmentUrl(shown)} download={shown.name}><DownloadIcon aria-hidden /> Télécharger ({formatSize(shown.size)})</a>
              </Button>
            </>
          ) : null}
        </DialogContent>
      </Dialog>
    </>
  )
}
