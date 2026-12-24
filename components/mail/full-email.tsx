"use client"

import { useMemo, useState } from "react"
import { ChevronDownIcon, ForwardIcon, ReplyIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog"
import { FileRow, Pictures, isPicture } from "@/components/mail/attachments"
import { useMail } from "@/components/mail/context"
import { EmailFrame } from "@/components/mail/email-frame"
import { MessageText } from "@/components/mail/message-text"
import type { Address, Message } from "@/lib/gmail/types"
import { readLetter } from "@/lib/mail/body"
import { fullDate } from "@/lib/mail/dates"
import { cn } from "@/lib/utils"

/** Le premier bouton ne doit pas paraître choisi d'avance. */
const focusWindow = (e: Event) => {
  e.preventDefault()
  if (e.currentTarget instanceof HTMLElement) e.currentTarget.focus()
}

const people = (list: readonly Address[]) => list.map((a) => (a.name ? `${a.name} <${a.email}>` : a.email)).join(", ")

/** L'e-mail tel qu'il a été envoyé, dans la mise en page de son auteur. */
function Original({ message }: { message: Message }) {
  return (
    <div className="bg-white">
      {message.html ? <EmailFrame message={message} full /> : <pre className="p-4 font-sans text-[0.9375rem] leading-relaxed wrap-anywhere whitespace-pre-wrap text-[oklch(0.24_0.045_265)] md:p-6">{message.text}</pre>}
    </div>
  )
}

/** Le message et sa signature d'abord. Ce qu'il cite est replié : c'est déjà dans la discussion. */
function Reading({ message }: { message: Message }) {
  const letter = useMemo(() => readLetter(message), [message])
  const [unfolded, setUnfolded] = useState(false)
  const [original, setOriginal] = useState(false)
  if (!letter) return <Original message={message} />
  const { segments, history } = letter
  return (
    <>
      {original ? (
        <Original message={message} />
      ) : (
        <div className="px-4 py-5 md:px-6">
          {segments.some((s) => s.text.trim()) ? <MessageText segments={segments} className="max-w-[68ch] text-base leading-relaxed" /> : <p className="text-muted-foreground italic">Message sans texte</p>}
          {history.length ? (
            <div className="mt-6">
              <Button variant="secondary" size="touch" aria-expanded={unfolded} onClick={() => setUnfolded(!unfolded)}>
                {history.length > 1 ? `${history.length} messages précédents` : "Message précédent"}
                <ChevronDownIcon aria-hidden className={cn("transition-transform", unfolded && "rotate-180")} />
              </Button>
              {unfolded ? (
                <ol className="mt-2 divide-y">
                  {history.map((quoted, i) => (
                    <li key={i} className="py-5">
                      {quoted.who || quoted.when ? (
                        <p className="mb-2 flex flex-wrap items-baseline gap-x-2 text-sm">
                          <span className="font-semibold">{quoted.who}</span>
                          <span className="text-muted-foreground first-letter:uppercase">{quoted.when}</span>
                        </p>
                      ) : null}
                      <MessageText segments={quoted.segments} className="max-w-[68ch] text-[0.9375rem] leading-relaxed" />
                    </li>
                  ))}
                </ol>
              ) : null}
            </div>
          ) : null}
        </div>
      )}
      <div className="px-2 pb-4 md:px-4">
        <Button variant="ghost" size="touch" className="px-2 text-muted-foreground" onClick={() => setOriginal(!original)}>{original ? "Revenir à la version lisible" : "Voir la mise en page d'origine"}</Button>
      </div>
    </>
  )
}

/** Un message en grand : qui, quand, et tout ce que la bulle abrège. */
export function FullEmail({ message, onClose, onReply }: { message: Message | null; onClose: () => void; onReply?: (message: Message) => void }) {
  const { compose } = useMail()
  const rows = message ? ([["De", [message.from]], ["À", message.to], ["Cc", message.cc], ["Cci", message.bcc]] as const).filter(([, list]) => list.length) : []
  // Une image glissée dans un simple message n'a plus sa place dans le texte : elle rejoint les pièces jointes.
  const loose = Boolean(message && readLetter(message))
  const pictures = message?.attachments.filter((f) => (!f.inline || (loose && f.size > 12_000)) && isPicture(f)) ?? []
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
            <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain">
              <Reading key={message.id} message={message} />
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
