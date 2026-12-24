"use client"

import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react"
import { ChevronDownIcon, ForwardIcon, ReplyIcon } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog"
import { FileRow, Pictures, isPicture } from "@/components/mail/attachments"
import { MailAvatar, hueOf } from "@/components/mail/avatar"
import { useMail } from "@/components/mail/context"
import { EmailFrame } from "@/components/mail/email-frame"
import { MessageText } from "@/components/mail/message-text"
import { focusWindow } from "@/lib/focus"
import type { Address, Message } from "@/lib/gmail/types"
import { readLetter, type Quoted } from "@/lib/mail/body"
import { fullDate } from "@/lib/mail/dates"
import { displayName } from "@/lib/mail/format"
import { cn } from "@/lib/utils"

const people = (list: readonly Address[]) => list.map((a) => (a.name ? `${a.name} <${a.email}>` : a.email)).join(", ")

/** L'e-mail tel qu'il a été envoyé, dans la mise en page de son auteur. */
function Original({ message }: { message: Message }) {
  return (
    <div className="bg-white">
      {message.html ? <EmailFrame message={message} full /> : <pre className="p-4 font-sans text-[0.9375rem] leading-relaxed wrap-anywhere whitespace-pre-wrap text-[oklch(0.24_0.045_265)] duo:p-6">{message.text}</pre>}
    </div>
  )
}

const plainName = (name: string) => name.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().split(/[\s,]+/).filter(Boolean).sort().join(" ")

/** Un e-mail cité ne donne souvent qu'un nom : on le rapproche des personnes de l'échange, pour garder leur couleur. */
function authorOf(quoted: Quoted, known: Address[]): Address {
  if (quoted.email) return known.find((a) => a.email.toLowerCase() === quoted.email) ?? { name: quoted.who, email: quoted.email }
  return known.find((a) => a.name && plainName(a.name) === plainName(quoted.who)) ?? { name: quoted.who, email: quoted.who }
}

/** Les messages cités se lisent comme la discussion : les miens en jaune à droite, chacun des autres avec sa couleur. */
function History({ message, history }: { message: Message; history: Quoted[] }) {
  const { me, mine } = useMail()
  const known = [message.from, ...message.to, ...message.cc, { name: me.name, email: me.email }]
  return (
    <ol className="relative mt-3 -mx-2 flex flex-col gap-2.5 rounded-2xl bg-chat p-2 duo:p-3">
      {history.map((quoted, i) => {
        const author = authorOf(quoted, known)
        const fromMe = mine.has(author.email.toLowerCase())
        return (
          <li
            key={i}
            className={cn(
              "w-fit max-w-[94%] rounded-[1.125rem] px-3.5 py-2.5 shadow-bubble duo:max-w-[88%] duo:px-4 duo:py-3",
              fromMe ? "self-end rounded-br-[0.3rem] bg-mine text-mine-foreground" : "self-start rounded-bl-[0.3rem] bg-bubble text-bubble-foreground",
            )}
          >
            {quoted.who || quoted.when ? (
              <div className="mb-2 flex items-center gap-2.5">
                {quoted.who && !fromMe ? <MailAvatar kind="person" people={[author]} className="size-8 text-xs" /> : null}
                <p className="min-w-0 text-sm leading-snug">
                  {quoted.who ? <span className={cn("block font-bold", !fromMe && "tint-text")} style={{ "--hue": hueOf(author.email) } as CSSProperties}>{fromMe ? "Toi" : displayName(author)}</span> : null}
                  {quoted.when ? <span className={cn("block first-letter:uppercase", fromMe ? "text-mine-muted" : "text-muted-foreground")}>{quoted.when}</span> : null}
                </p>
              </div>
            ) : null}
            <MessageText segments={quoted.segments} className="max-w-[68ch] text-[0.9375rem] leading-relaxed" />
          </li>
        )
      })}
    </ol>
  )
}

/** Le message et sa signature d'abord. Ce qu'il cite est replié : c'est déjà dans la discussion. */
function Reading({ message }: { message: Message }) {
  const letter = useMemo(() => readLetter(message), [message])
  const [unfolded, setUnfolded] = useState(false)
  const [original, setOriginal] = useState(false)
  const past = useRef<HTMLDivElement>(null)
  // Sur un petit écran, l'historique s'ouvrirait sous le bord : on l'amène dans la vue.
  useEffect(() => {
    if (!unfolded) return
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    past.current?.scrollIntoView({ block: "nearest", behavior: still ? "auto" : "smooth" })
  }, [unfolded])
  if (!letter) return <Original message={message} />
  const { segments, history } = letter
  return (
    <>
      {original ? (
        <Original message={message} />
      ) : (
        <div className="px-4 py-5 duo:px-6">
          {segments.some((s) => s.text.trim()) ? <MessageText segments={segments} className="max-w-[68ch] text-base leading-relaxed" /> : <p className="text-muted-foreground italic">Message sans texte</p>}
          {history.length ? (
            <div ref={past} className="mt-6 scroll-my-3">
              <Button variant="secondary" size="touch" aria-expanded={unfolded} onClick={() => setUnfolded(!unfolded)}>
                {history.length > 1 ? `${history.length} messages précédents` : "Message précédent"}
                <ChevronDownIcon aria-hidden className={cn("transition-transform", unfolded && "rotate-180")} />
              </Button>
              {unfolded ? (
                <History message={message} history={history} />
              ) : null}
            </div>
          ) : null}
        </div>
      )}
      <div className="px-2 pb-4 duo:px-4">
        <Button variant="ghost" size="touch" className="px-2 text-muted-foreground" onClick={() => setOriginal(!original)}>{original ? "Revenir à la version lisible" : "Voir la mise en page d'origine"}</Button>
      </div>
    </>
  )
}

/** Un message en grand : qui, quand, et tout ce que la bulle abrège. */
export function FullEmail({ message, onClose, onReply }: { message: Message | null; onClose: () => void; onReply?: (message: Message) => void }) {
  const { compose, mine } = useMail()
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
            {/* Couché, l'en-tête défile avec le message : il prendrait sinon tout l'écran. */}
            <div className="flex min-h-0 flex-1 flex-col flat:block flat:overflow-y-auto">
            <div className="shrink-0 border-b px-4 pt-4 pb-3 duo:px-6">
              <DialogTitle className="pr-12 text-lg leading-snug font-bold text-balance">{message.subject || "Sans objet"}</DialogTitle>
              <DialogDescription className="mt-1 first-letter:uppercase">{fullDate(message.date)}</DialogDescription>
              <dl className="mt-3 grid max-h-32 grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-0.5 overflow-y-auto text-sm">
                {rows.map(([name, list]) => (
                  <div key={name} className="contents"><dt className="text-muted-foreground">{name}</dt><dd className="wrap-anywhere">
                      {name === "De" && message.from.name && !mine.has(message.from.email) ? (
                        <><span className="tint-text font-semibold" style={{ "--hue": hueOf(message.from.email) } as CSSProperties}>{message.from.name}</span> &lt;{message.from.email}&gt;</>
                      ) : people(list)}
                    </dd></div>
                ))}
              </dl>
            </div>
            <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain flat:overflow-visible">
              <Reading key={message.id} message={message} />
            </div>
            </div>
            {pictures.length || files.length ? (
              <div className="grid max-h-56 shrink-0 gap-2 overflow-y-auto border-t p-3 sm:grid-cols-2">
                {pictures.length ? <Pictures files={pictures} /> : null}
                {files.map((file) => <FileRow key={file.id} file={file} />)}
              </div>
            ) : null}
            <div className="flex shrink-0 justify-end gap-2 border-t p-3 pb-[calc(env(safe-area-inset-bottom)+0.75rem)] flat:py-1.5 flat:pb-[max(0.375rem,env(safe-area-inset-bottom))] duo:pb-3">
              <Button variant="outline" size="touch" onClick={() => { onClose(); compose({ forward: message }) }}><ForwardIcon aria-hidden /> Transférer</Button>
              {onReply ? <Button size="touch" onClick={() => { onClose(); onReply(message) }}><ReplyIcon aria-hidden /> Répondre</Button> : null}
            </div>
          </>
        ) : null}
      </DialogContent>
    </Dialog>
  )
}
