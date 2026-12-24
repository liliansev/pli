"use client"

import { ForwardIcon, ReplyIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog"
import { FileRow, Pictures, isPicture } from "@/components/mail/attachments"
import { useMail } from "@/components/mail/context"
import { EmailFrame } from "@/components/mail/email-frame"
import type { Address, Message } from "@/lib/gmail/types"
import { fullDate } from "@/lib/mail/dates"

/** Le premier bouton ne doit pas paraître choisi d'avance. */
const focusWindow = (e: Event) => {
  e.preventDefault()
  if (e.currentTarget instanceof HTMLElement) e.currentTarget.focus()
}

const people = (list: readonly Address[]) => list.map((a) => (a.name ? `${a.name} <${a.email}>` : a.email)).join(", ")

/** L'e-mail tel qu'il a été envoyé : en-têtes, signature et citations comprises. */
export function FullEmail({ message, onClose, onReply }: { message: Message | null; onClose: () => void; onReply?: (message: Message) => void }) {
  const { compose } = useMail()
  const rows = message ? ([["De", [message.from]], ["À", message.to], ["Cc", message.cc], ["Cci", message.bcc]] as const).filter(([, list]) => list.length) : []
  const pictures = message?.attachments.filter((f) => !f.inline && isPicture(f)) ?? []
  const files = message?.attachments.filter((f) => !f.inline && !isPicture(f)) ?? []
  return (
    <Dialog open={Boolean(message)} onOpenChange={(open) => !open && onClose()}>
      <DialogContent onOpenAutoFocus={focusWindow} className="full-screen-mobile flex max-h-[88dvh] flex-col gap-0 p-0 sm:max-w-3xl">
        {message ? (
          <>
            <div className="shrink-0 border-b px-4 pt-4 pb-3 md:px-6">
              <DialogTitle className="pr-12 text-lg leading-snug font-bold text-balance">{message.subject || "Sans objet"}</DialogTitle>
              <DialogDescription className="mt-1 first-letter:uppercase">{fullDate(message.date)}</DialogDescription>
              <dl className="mt-3 grid max-h-32 grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-0.5 overflow-y-auto text-sm">
                {rows.map(([name, list]) => (
                  <div key={name} className="contents"><dt className="text-muted-foreground">{name}</dt><dd className="wrap-anywhere">{people(list)}</dd></div>
                ))}
              </dl>
            </div>
            <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain bg-white">
              {message.html ? <EmailFrame key={message.id} message={message} full /> : <pre className="p-4 font-sans text-[0.9375rem] leading-relaxed wrap-anywhere whitespace-pre-wrap text-[oklch(0.24_0.045_265)] md:p-6">{message.text}</pre>}
            </div>
            {pictures.length || files.length ? (
              <div className="grid max-h-56 shrink-0 gap-2 overflow-y-auto border-t p-3 sm:grid-cols-2">
                {pictures.length ? <Pictures files={pictures} /> : null}
                {files.map((file) => <FileRow key={file.id} file={file} />)}
              </div>
            ) : null}
            <div className="flex shrink-0 justify-end gap-2 border-t p-3 pb-[calc(env(safe-area-inset-bottom)+0.75rem)]">
              <Button variant="outline" size="touch" onClick={() => { onClose(); compose({ forward: message }) }}><ForwardIcon aria-hidden /> Transférer</Button>
              {onReply ? <Button size="touch" onClick={() => { onClose(); onReply(message) }}><ReplyIcon aria-hidden /> Répondre</Button> : null}
            </div>
          </>
        ) : null}
      </DialogContent>
    </Dialog>
  )
}
