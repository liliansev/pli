"use client"

import { useMemo, useState } from "react"
import { PlusIcon, Trash2Icon } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { useMail } from "@/components/mail/context"
import { CriteriaForm, Group } from "@/components/mail/filters"
import { useDebounced } from "@/hooks/use-debounced"
import { useThreads } from "@/hooks/use-mailbox"
import { useTouch } from "@/hooks/use-media"
import { focusWindow } from "@/lib/focus"
import { groupThreads } from "@/lib/mail/conversations"
import { canPreview, criteriaRequest, fits, isEmpty, readCriteria, SCOPES, scopeTitle, STARTERS, tidy } from "@/lib/mail/criteria"
import { preferences } from "@/lib/store"
import type { Criteria, SavedView } from "@/lib/validations/views"

/** Une vue à créer (sans identifiant) ou à modifier. */
export type ViewDraft = Partial<SavedView>

export function ViewDialog({ draft, onClose }: { draft: ViewDraft | null; onClose: () => void }) {
  // Pendant la fermeture, la fenêtre garde son contenu.
  const [last, setLast] = useState(draft)
  const touch = useTouch()
  if (draft && draft !== last) setLast(draft)
  return (
    <Dialog open={Boolean(draft)} onOpenChange={(open) => !open && onClose()}>
      <DialogContent onOpenAutoFocus={touch ? focusWindow : undefined} className="full-screen-mobile flex flex-col gap-0 overflow-hidden p-0 sm:max-w-lg duo:max-h-[min(46rem,90dvh)]">
        <DialogTitle className="flex h-15 shrink-0 items-center px-4 text-lg font-bold flat:h-13 duo:px-6">{last?.id ? "Modifier la vue" : "Nouvelle vue"}</DialogTitle>
        {last ? <ViewForm key={last.id ?? "new"} draft={last} onClose={onClose} /> : null}
      </DialogContent>
    </Dialog>
  )
}

/** Ce que la vue montrerait maintenant : on ne la crée pas à l'aveugle. */
function Found({ scope, criteria }: { scope: string; criteria: Criteria }) {
  const { labels, mine } = useMail()
  const { grouping } = preferences.use()
  const settled = useDebounced(criteria, 400)
  const list = useThreads(scope, "", useMemo(() => criteriaRequest(scope, settled, labels), [scope, settled, labels]), canPreview(settled))
  const count = useMemo(() => groupThreads(list.threads, mine, grouping, scope).filter((c) => fits(c, settled, mine)).length, [list.threads, mine, grouping, scope, settled])
  if (list.isError) return null
  if (settled !== criteria || list.isPending || list.isPlaceholderData) return "Recherche…"
  if (!count) return list.hasNextPage ? "Rien de récent." : "Rien pour l'instant."
  return `${count}${list.hasNextPage ? "+" : ""} discussion${count > 1 ? "s" : ""}`
}

function ViewForm({ draft, onClose }: { draft: ViewDraft; onClose: () => void }) {
  const { labels, place, views, setView, saveView, removeView } = useMail()
  const [criteria, setCriteria] = useState(draft.criteria ?? {})
  const [scope, setScope] = useState(draft.scope ?? "INBOX")
  // Tant qu'on n'a rien tapé, le nom suit les critères.
  const [typed, setTyped] = useState(draft.name)
  const suggestion = readCriteria(criteria, labels).slice(0, 2).map((p) => p.text).join(", ").slice(0, 60)
  const examples = draft.id || !isEmpty(criteria) ? [] : STARTERS.filter((s) => !views.some((v) => v.name === s.name))
  const name = typed ?? suggestion
  const scopes = [...SCOPES, ...(SCOPES.some((s) => s === scope) ? [] : [scope])]
  const ready = Boolean(name.trim()) && !isEmpty(criteria)

  const save = () => {
    const view = saveView({ id: draft.id, name: name.trim(), scope, criteria: tidy(criteria) })
    onClose()
    setView(view.id)
    toast(draft.id ? "Vue enregistrée" : `Vue « ${view.name} » créée`)
  }
  const remove = (id: string) => {
    const restore = removeView(id)
    onClose()
    if (place === id) setView("INBOX")
    toast("Vue supprimée", { action: { label: "Annuler", onClick: restore } })
  }

  return (
    <form className="flex min-h-0 flex-1 flex-col" onSubmit={(e) => { e.preventDefault(); if (ready) save() }}>
      <div className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain px-4 pt-1 pb-6 duo:px-6">
        <DialogDescription className="text-pretty">Une vue garde un filtre à portée de main. Elle se met à jour toute seule, ne change rien dans Gmail et reste sur cet appareil.</DialogDescription>
        {examples.length ? (
          <Group title="Partir d'un exemple">
            {examples.map((s) => (
              <Button key={s.name} type="button" variant="secondary" onClick={() => { setTyped(s.name); setScope(s.scope); setCriteria(s.criteria) }} className="relative h-9 gap-1.5 rounded-full pr-3.5 pl-3 before:absolute before:-inset-y-[5px] before:inset-x-0 mouse:h-8">
                <PlusIcon aria-hidden className="size-3.5" />{s.name}
              </Button>
            ))}
          </Group>
        ) : null}
        <div className="flex flex-col gap-2">
          <Label htmlFor="view-name">Nom</Label>
          <Input id="view-name" value={name} onChange={(e) => setTyped(e.target.value)} placeholder="Clients à relancer" maxLength={60} autoComplete="off" enterKeyHint="done" className="h-11 mouse:h-9" />
        </div>
        <div className="flex flex-col gap-2">
          <Label htmlFor="view-scope">Chercher dans</Label>
          <Select value={scope} onValueChange={setScope}>
            <SelectTrigger id="view-scope" className="h-11! w-full mouse:h-9!"><SelectValue /></SelectTrigger>
            <SelectContent>{scopes.map((id) => <SelectItem key={id} value={id}>{scopeTitle(id, labels)}</SelectItem>)}</SelectContent>
          </Select>
        </div>
        <CriteriaForm criteria={criteria} onChange={setCriteria} />
      </div>
      <div className="shrink-0 border-t pb-safe">
        <div className="flex items-center gap-2 px-4 py-3 flat:py-2 duo:px-6">
          {draft.id ? <Button type="button" variant="ghost" size="icon-touch" aria-label="Supprimer la vue" title="Supprimer la vue" className="text-destructive hover:text-destructive" onClick={() => remove(draft.id ?? "")}><Trash2Icon /></Button> : null}
          <p role="status" className="min-w-0 flex-1 text-sm text-muted-foreground">{isEmpty(criteria) ? "Choisis au moins un critère." : name.trim() ? <Found scope={scope} criteria={criteria} /> : "Donne un nom à la vue."}</p>
          <Button type="submit" size="touch" className="ml-auto" disabled={!ready}>{draft.id ? "Enregistrer" : "Créer la vue"}</Button>
        </div>
      </div>
    </form>
  )
}
