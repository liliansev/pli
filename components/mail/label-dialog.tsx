"use client"

import { useState } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { CheckIcon, MinusIcon, PlusIcon } from "lucide-react"
import { toast } from "sonner"
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command"
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog"
import { useMail } from "@/components/mail/context"
import { LabelDot } from "@/components/mail/sidebar"
import { keys } from "@/hooks/use-mailbox"
import { useTouch } from "@/hooks/use-media"
import { api } from "@/lib/api"
import { focusWindow } from "@/lib/focus"
import type { Label, ThreadSummary } from "@/lib/gmail/types"
import { hash } from "@/lib/hash"
import { LABEL_COLORS } from "@/lib/mail/colors"
import { cn } from "@/lib/utils"

type State = "all" | "some" | "none"
const stateOf = (threads: ThreadSummary[], id: string): State => {
  const count = threads.filter((t) => t.messages.some((m) => m.labelIds.includes(id))).length
  return count === 0 ? "none" : count === threads.length ? "all" : "some"
}

/** Cocher, décocher ou créer un libellé : chaque geste s'applique tout de suite. */
export function LabelDialog({ threads, onClose }: { threads: ThreadSummary[] | null; onClose: () => void }) {
  // Pendant la fermeture, la fenêtre garde son contenu : elle ne se vide pas sous les yeux.
  const [last, setLast] = useState(threads)
  // Au doigt, le clavier ne surgit pas tout seul : on coche plus souvent qu'on ne cherche.
  const touch = useTouch()
  if (threads && threads !== last) setLast(threads)
  return (
    <Dialog open={Boolean(threads)} onOpenChange={(open) => !open && onClose()}>
      <DialogContent onOpenAutoFocus={touch ? focusWindow : undefined} className="top-[12dvh] translate-y-0 gap-0 overflow-hidden p-0 flat:top-2 duo:top-1/4">
        <div className="px-4 pt-4 pb-1">
          <DialogTitle className="text-base font-bold">Libellés</DialogTitle>
          <DialogDescription className="mt-1">{last && last.length > 1 ? `Pour ${last.length} sujets` : "Pour ce sujet"}</DialogDescription>
        </div>
        {last ? <LabelPicker threads={last} /> : null}
      </DialogContent>
    </Dialog>
  )
}

function LabelPicker({ threads }: { threads: ThreadSummary[] }) {
  const { labels, actions } = useMail()
  const client = useQueryClient()
  const [search, setSearch] = useState("")
  const [changed, setChanged] = useState<Record<string, State>>({})
  const [creating, setCreating] = useState(false)
  const own = labels.filter((l) => l.type === "user")
  const name = search.trim()
  const exists = own.some((l) => l.name.toLowerCase() === name.toLowerCase())

  const toggle = (label: Label) => {
    const on = (changed[label.id] ?? stateOf(threads, label.id)) !== "all"
    setChanged((c) => ({ ...c, [label.id]: on ? "all" : "none" }))
    void actions.change({ threads, ...(on ? { add: [label.id] } : { remove: [label.id] }) })
  }
  const create = async () => {
    setCreating(true)
    try {
      const label = await api.createLabel({ name, color: LABEL_COLORS[hash(name) % LABEL_COLORS.length].color })
      await client.invalidateQueries({ queryKey: keys.labels })
      setSearch("")
      setChanged((c) => ({ ...c, [label.id]: "all" }))
      await actions.change({ threads, add: [label.id] })
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Le libellé n'a pas pu être créé.")
    } finally {
      setCreating(false)
    }
  }

  return (
    <Command className="rounded-none! p-2">
      <CommandInput value={search} onValueChange={setSearch} placeholder="Chercher ou créer un libellé" className="text-base mouse:text-sm" />
      <CommandList className="mt-1 max-h-[clamp(5.5rem,calc(var(--app-height,100dvh)-13rem),22rem)]">
        {!name ? <CommandEmpty>Tape un nom pour créer ton premier libellé.</CommandEmpty> : null}
        <CommandGroup>
          {own.map((label) => {
            const state = changed[label.id] ?? stateOf(threads, label.id)
            return (
              <CommandItem key={label.id} value={label.name} onSelect={() => toggle(label)} className="min-h-11 gap-3 mouse:min-h-10 [&>svg:last-child]:hidden">
                <LabelDot label={label} />
                <span className="min-w-0 flex-1 truncate">{label.name}</span>
                <span className="sr-only">{state === "all" ? "ajouté" : state === "some" ? "ajouté à certains sujets" : "non ajouté"}</span>
                <span aria-hidden className={cn("flex size-5 items-center justify-center rounded-[5px] border border-input", state !== "none" && "border-primary bg-primary text-primary-foreground")}>
                  {state === "all" ? <CheckIcon className="size-3.5 text-current!" /> : state === "some" ? <MinusIcon className="size-3.5 text-current!" /> : null}
                </span>
              </CommandItem>
            )
          })}
          {name && !exists ? (
            <CommandItem forceMount value={`creer-${name}`} disabled={creating} onSelect={() => void create()} className="min-h-11 gap-3 mouse:min-h-10 [&>svg:last-child]:hidden">
              <span className="flex size-3 items-center justify-center"><PlusIcon aria-hidden className="size-4" /></span>
              <span className="truncate">Créer « {name} »</span>
            </CommandItem>
          ) : null}
        </CommandGroup>
      </CommandList>
    </Command>
  )
}
