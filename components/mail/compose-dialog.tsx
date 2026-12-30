"use client"

import { useRef, useState } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { ForwardIcon, PaperclipIcon, SendHorizontalIcon, Trash2Icon, XIcon } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"
import { Textarea } from "@/components/ui/textarea"
import { EmojiButton, FileChips, mergeFiles } from "@/components/mail/composer"
import { useMail, type ComposeRequest } from "@/components/mail/context"
import { Recipients, parseAddresses } from "@/components/mail/recipients"
import { discardedDrafts, keys, useSettings } from "@/hooks/use-mailbox"
import { api, attachmentUrl } from "@/lib/api"
import type { Address } from "@/lib/gmail/types"
import { readBody } from "@/lib/mail/body"
import { displayName, htmlToPlain, stripSubjectPrefix } from "@/lib/mail/format"
import { enqueue, recall } from "@/lib/mail/outbox"
import { preferences } from "@/lib/store"
import type { Outgoing } from "@/lib/validations/mail"

const DRAFT_TOAST = "draft-saved"

export type ComposeState = { id: number; request: ComposeRequest; files?: File[]; cc?: Address[]; bcc?: Address[] }

export function ComposeDialog({ state, onClose, reopen }: { state: ComposeState | null; onClose: () => void; reopen: (state: Omit<ComposeState, "id">) => void }) {
  return state ? <ComposeWindow key={state.id} state={state} onClose={onClose} reopen={reopen} /> : null
}

function ComposeWindow({ state, onClose, reopen }: { state: ComposeState; onClose: () => void; reopen: (state: Omit<ComposeState, "id">) => void }) {
  const { open: openConversation } = useMail()
  const client = useQueryClient()
  const { request } = state
  const { draft, forward } = request
  const [to, setTo] = useState<Address[]>(request.to ?? draft?.message.to ?? [])
  const [cc, setCc] = useState<Address[]>(state.cc ?? draft?.message.cc ?? [])
  const [bcc, setBcc] = useState<Address[]>(state.bcc ?? draft?.message.bcc ?? [])
  const [typed, setTyped] = useState({ to: "", cc: "", bcc: "" })
  const [copies, setCopies] = useState(cc.length + bcc.length > 0)
  const [asked, setAsked] = useState(false)
  const [subject, setSubject] = useState(request.subject ?? draft?.message.subject ?? (forward ? `Tr: ${stripSubjectPrefix(forward.subject)}` : ""))
  const [text, setText] = useState(() => {
    if (request.text !== undefined) return request.text
    if (!draft) return ""
    const body = readBody(draft.message)
    return body.kind === "text" ? body.plain : draft.message.text
  })
  const [files, setFiles] = useState<File[]>(state.files ?? [])
  const [kept, setKept] = useState(draft?.message.attachments.filter((a) => !a.inline) ?? [])
  const [error, setError] = useState("")
  const [busy, setBusy] = useState(false)
  // Une fenêtre rouverte par « Annuler » contient déjà du texte jamais enregistré.
  const initial = useRef(state.files ? "" : JSON.stringify([to, cc, bcc, subject, text]))
  const picker = useRef<HTMLInputElement>(null)
  // Un brouillon enregistré porte déjà sa signature dans le texte.
  const signature = htmlToPlain(useSettings(!draft).data?.sendAs.find((s) => s.isDefault)?.signature ?? "")
  const body = useRef<HTMLTextAreaElement>(null)
  const placed = useRef(false)

  /** Ce qui est tapé sans être validé compte aussi comme destinataire. */
  const everyone = () => {
    const read = (list: Address[], raw: string) => {
      const { valid, rest } = parseAddresses(raw)
      return { list: [...list, ...valid.filter((v) => !list.some((a) => a.email === v.email))], rest }
    }
    return { to: read(to, typed.to), cc: read(cc, typed.cc), bcc: read(bcc, typed.bcc) }
  }
  const input = (): Outgoing => {
    const all = everyone()
    return {
      to: all.to.list, cc: all.cc.list, bcc: all.bcc.list, subject: subject.trim(), text,
      forwardId: forward?.id, signature: !draft, draftId: draft?.id,
    }
  }
  /** Les fichiers déjà dans le brouillon sont relus : Gmail remplace le brouillon entier à chaque envoi. */
  const allFiles = async () => {
    const previous = await Promise.all(
      kept.map(async (a) => {
        const response = await fetch(attachmentUrl(a))
        if (!response.ok) throw new Error(`Impossible de relire « ${a.name} ».`)
        return new File([await response.blob()], a.name, { type: a.mime })
      }),
    )
    return [...previous, ...files]
  }

  const refreshDrafts = () => Promise.all([keys.drafts, keys.labels].map((queryKey) => client.invalidateQueries({ queryKey })))

  async function send() {
    const all = everyone()
    const wrong = [all.to.rest, all.cc.rest, all.bcc.rest].find(Boolean)
    if (wrong) return setError(`« ${wrong} » n'est pas une adresse e-mail.`)
    if (!all.to.list.length && !all.cc.list.length && !all.bcc.list.length) return setError("Ajoute au moins un destinataire.")
    if (!text.trim() && !files.length && !kept.length && !forward) {
      toast("Écris un message avant de l'envoyer.")
      return body.current?.focus()
    }
    setBusy(true)
    try {
      const outgoing = input()
      toast.dismiss(DRAFT_TOAST)
      const attached = await allFiles()
      const people = [...all.to.list, ...all.cc.list]
      const key = people.length === 1 ? `p:${people[0].email}` : people.length ? `g:${people.map((p) => p.email).sort().join("+")}` : ""
      const id = enqueue(key || "none", outgoing, attached)
      onClose()
      if (key) openConversation(key)
      const { undoSeconds } = preferences.get()
      if (!key && undoSeconds) {
        toast("Message envoyé", {
          duration: undoSeconds * 1000,
          action: {
            label: "Annuler",
            onClick: () => {
              if (recall(id)) reopen({ request: { ...request, to: all.to.list, subject, text }, files: attached, cc: all.cc.list, bcc: all.bcc.list })
            },
          },
        })
      }
    } catch (e) {
      toast.error(e instanceof Error ? e.message : "Le message n'a pas pu partir.")
      setBusy(false)
    }
  }

  const isUnchanged = () => {
    const all = everyone()
    return JSON.stringify([all.to.list, all.cc.list, all.bcc.list, subject, text]) === initial.current && !files.length && kept.length === (draft?.message.attachments.filter((a) => !a.inline).length ?? 0)
  }

  /** Fermer ne perd rien : ce qui est commencé devient un brouillon Gmail. */
  async function dismiss() {
    const all = everyone()
    const unchanged = isUnchanged()
    onClose()
    if (unchanged) return
    try {
      const saved = await api.saveDraft(input(), await allFiles(), draft?.id)
      await refreshDrafts()
      toast("Brouillon enregistré", draft ? undefined : { id: DRAFT_TOAST, action: { label: "Supprimer", onClick: () => void api.deleteDraft(saved.id).then(refreshDrafts).catch(() => toast.error("Le brouillon n'a pas pu être supprimé.")) } })
    } catch (e) {
      toast.error(e instanceof Error ? e.message : "Le brouillon n'a pas pu être enregistré.", {
        duration: 15_000,
        action: { label: "Rouvrir", onClick: () => reopen({ request: { ...request, to: all.to.list, subject, text }, files, cc: all.cc.list, bcc: all.bcc.list }) },
      })
    }
  }

  /** Le brouillon Gmail n'est effacé qu'une fois le délai d'annulation passé. */
  function discard() {
    const all = everyone()
    const unchanged = isUnchanged()
    onClose()
    if (!draft && unchanged) return
    let settled = false
    const restore = () => draft && discardedDrafts.set((ids) => ids.filter((id) => id !== draft.id))
    const erase = async () => {
      if (settled || !draft) return
      settled = true
      try {
        await api.deleteDraft(draft.id)
        await refreshDrafts()
      } catch (e) {
        toast.error(e instanceof Error ? e.message : "Le brouillon n'a pas pu être supprimé.")
      }
      restore()
    }
    if (draft) discardedDrafts.set((ids) => [...ids, draft.id])
    toast(draft ? "Brouillon supprimé" : "Message abandonné", {
      duration: 8000,
      onAutoClose: () => void erase(),
      onDismiss: () => void erase(),
      action: {
        label: "Annuler",
        onClick: () => {
          if (settled) return
          settled = true
          restore()
          reopen({ request: { ...request, to: all.to.list, subject, text }, files, cc: all.cc.list, bcc: all.bcc.list })
        },
      },
    })
  }

  const title = forward ? "Transférer" : draft ? "Brouillon" : "Nouveau message"
  return (
    <Dialog open onOpenChange={(open) => !open && void dismiss()}>
      <DialogContent
        showCloseButton={false}
        aria-describedby={undefined}
        onInteractOutside={(e) => e.preventDefault()}
        onEscapeKeyDown={(e) => {
          // Échap referme d'abord les suggestions, puis la fenêtre.
          if (document.activeElement?.getAttribute("aria-expanded") === "true") e.preventDefault()
        }}
        onDragOver={(e) => e.preventDefault()}
        onDrop={(e) => {
          e.preventDefault()
          setFiles((c) => mergeFiles(c, e.dataTransfer.files))
        }}
        onKeyDown={(e) => {
          if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) void send()
        }}
        className="full-screen-mobile flex flex-col gap-0 p-0 flat:overflow-y-auto sm:max-w-2xl duo:h-[min(40rem,86dvh)]"
      >
        <div className="flex h-14 shrink-0 items-center gap-1 border-b pr-2 pl-2 flat:sticky flat:top-0 flat:z-30 flat:h-13 flat:bg-popover duo:pl-3">
          <Button variant="ghost" size="icon-touch" aria-label="Fermer et garder en brouillon" onClick={() => void dismiss()}><XIcon /></Button>
          <DialogTitle className="min-w-0 flex-1 truncate text-base font-bold">{title}</DialogTitle>
          <Button onClick={() => void send()} disabled={busy} size="touch" className="bg-signal text-signal-foreground hover:bg-signal hover:brightness-95">
            Envoyer <SendHorizontalIcon aria-hidden className="max-[22.5rem]:hidden" />
          </Button>
        </div>
        <Recipients label="À" value={to} onChange={(v) => { setTo(v); setError("") }} text={typed.to} onText={(v) => setTyped((t) => ({ ...t, to: v }))} autoFocus={!to.length} error={error}>
          {copies ? null : <Button variant="ghost" className="relative h-9 text-muted-foreground before:absolute before:-inset-y-[5px] before:inset-x-0 mouse:h-8" onClick={(e) => { e.stopPropagation(); setAsked(true); setCopies(true) }}>Cc / Cci</Button>}
        </Recipients>
        {copies ? (
          <>
            <Recipients label="Cc" autoFocus={asked} value={cc} onChange={setCc} text={typed.cc} onText={(v) => setTyped((t) => ({ ...t, cc: v }))} />
            <Recipients label="Cci" value={bcc} onChange={setBcc} text={typed.bcc} onText={(v) => setTyped((t) => ({ ...t, bcc: v }))} />
          </>
        ) : null}
        <input
          aria-label="Objet"
          placeholder="Objet"
          value={subject}
          onChange={(e) => setSubject(e.target.value)}
          className="h-12 shrink-0 border-b bg-transparent px-4 text-base font-semibold outline-none placeholder:font-normal placeholder:text-muted-foreground duo:px-5 mouse:text-[0.9375rem]"
        />
        <Textarea
          ref={body}
          aria-label="Message"
          placeholder="Écris ton message"
          autoFocus={to.length > 0}
          onFocus={(e) => {
            if (placed.current) return
            placed.current = true
            e.currentTarget.setSelectionRange(text.length, text.length)
          }}
          value={text}
          onChange={(e) => setText(e.target.value)}
          onPaste={(e) => {
            if (!e.clipboardData.files.length) return
            e.preventDefault()
            setFiles((c) => mergeFiles(c, e.clipboardData.files))
          }}
          className="min-h-32 flex-1 resize-none [field-sizing:fixed] flat:min-h-28 flat:flex-none flat:[field-sizing:content] rounded-none border-0 bg-transparent px-4 py-3 text-base leading-relaxed focus-visible:ring-0 duo:px-5 mouse:text-[0.9375rem] dark:bg-transparent"
        />
        {signature && !draft ? (
          <div className="shrink-0 px-4 pb-3 text-sm text-muted-foreground duo:px-5">
            <p className="sr-only">Ta signature sera ajoutée :</p>
            <p className="line-clamp-3 whitespace-pre-line">{signature}</p>
          </div>
        ) : null}
        <div className="flex max-h-40 shrink-0 flex-col gap-2 overflow-y-auto px-4 empty:hidden duo:px-5">
          {forward ? (
            <p className="flex items-center gap-2 rounded-xl bg-muted px-3 py-2 text-sm">
              <ForwardIcon aria-hidden className="size-4 shrink-0 text-muted-foreground" />
              <span className="min-w-0 truncate"><span className="font-medium">{displayName(forward.from)}</span> : {forward.subject || forward.snippet}{forward.attachments.length ? ` (${forward.attachments.length} fichier${forward.attachments.length > 1 ? "s" : ""} joint${forward.attachments.length > 1 ? "s" : ""})` : ""}</span>
            </p>
          ) : null}
          {kept.length ? (
            <ul className="flex flex-wrap gap-1.5">
              {kept.map((a) => (
                <li key={a.id} className="flex max-w-full items-center gap-2 rounded-lg bg-secondary pl-2.5 text-sm">
                  <PaperclipIcon aria-hidden className="size-4 shrink-0" /><span className="truncate">{a.name}</span>
                  <Button variant="ghost" size="icon" className="size-11 mouse:size-8" aria-label={`Retirer ${a.name}`} onClick={() => setKept((k) => k.filter((x) => x.id !== a.id))}><XIcon /></Button>
                </li>
              ))}
            </ul>
          ) : null}
          <FileChips files={files} onRemove={(i) => setFiles((c) => c.filter((_, j) => j !== i))} />
        </div>
        <div className="flex shrink-0 items-center gap-1 px-2 pt-2 pb-[calc(env(safe-area-inset-bottom)+0.5rem)] duo:px-3 duo:pb-2">
          <input ref={picker} type="file" multiple hidden onChange={(e) => { const added = [...(e.target.files ?? [])]; setFiles((c) => mergeFiles(c, added)); e.target.value = "" }} />
          <Button variant="ghost" size="icon-touch" aria-label="Joindre un fichier" onClick={() => picker.current?.click()}><PaperclipIcon /></Button>
          <EmojiButton onPick={(emoji) => setText((t) => t + emoji)} />
          <Button variant="ghost" size="icon-touch" aria-label={draft ? "Supprimer le brouillon" : "Abandonner le message"} className="ml-auto text-muted-foreground" onClick={discard}><Trash2Icon /></Button>
        </div>
      </DialogContent>
    </Dialog>
  )
}
