"use client"

import { useId, useState } from "react"
import { BookmarkCheckIcon, BookmarkPlusIcon, ListFilterIcon, RotateCcwIcon, XIcon } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import { Toggle } from "@/components/ui/toggle"
import { useMail } from "@/components/mail/context"
import { LabelDot } from "@/components/mail/sidebar"
import { focusWindow } from "@/lib/focus"
import { isEmpty, KINDS, PERIODS, readCriteria, sameCriteria, tidy, TURNS } from "@/lib/mail/criteria"
import type { Criteria } from "@/lib/validations/views"
import { cn } from "@/lib/utils"

type Edit = { criteria: Criteria; onChange: (criteria: Criteria) => void }
/** `null` rend à la vue les critères qu'elle a enregistrés. */
type Live = { criteria: Criteria; onChange: (criteria: Criteria | null) => void }

/** Pastille à choisir. Le dessin fait 36 px au doigt, la zone sensible 44. */
export function Pill({ className, ...props }: React.ComponentProps<typeof Toggle>) {
  return (
    <Toggle
      className={cn(
        "relative h-9 shrink-0 gap-1.5 rounded-full bg-muted px-3.5 text-muted-foreground before:absolute before:-inset-y-1 before:inset-x-0 mouse:h-8 mouse:px-3",
        "data-[state=on]:bg-primary data-[state=on]:text-primary-foreground data-[state=on]:hover:bg-primary data-[state=on]:hover:text-primary-foreground dark:data-[state=on]:bg-foreground dark:data-[state=on]:text-background dark:data-[state=on]:hover:bg-foreground dark:data-[state=on]:hover:text-background",
        className,
      )}
      {...props}
    />
  )
}

export function Group({ title, children }: { title: string; children: React.ReactNode }) {
  const id = useId()
  return (
    <div role="group" aria-labelledby={id}>
      <p id={id} className="mb-2 text-sm font-medium">{title}</p>
      {/* Sur le fond d'une fenêtre, le gris de champ ne suffit pas à dessiner une pastille : elle prend un contour. */}
      <div className="flex flex-wrap gap-x-1.5 gap-y-2 *:data-[state=off]:bg-transparent *:data-[state=off]:text-foreground *:data-[state=off]:ring-1 *:data-[state=off]:ring-input *:data-[state=off]:ring-inset *:data-[state=off]:hover:bg-muted">{children}</div>
    </div>
  )
}

/** Des choix qui s'excluent : toucher celui qui est pris le retire. */
function OneOf<T extends string>({ title, options, value, onPick }: { title: string; options: [T, string][]; value?: T; onPick: (value?: T) => void }) {
  return (
    <Group title={title}>
      {options.map(([id, name]) => <Pill key={id} pressed={value === id} onPressedChange={(on) => onPick(on ? id : undefined)}>{name}</Pill>)}
    </Group>
  )
}

/** Dans la liste, « Personnes » suffit. À côté de « Groupes », il faut dire que les groupes en font partie. */
const KIND_CHOICES: [NonNullable<Criteria["kind"]>, string][] = [["people", "Personnes et groupes"], ["group", "Groupes seulement"], ["channel", KINDS.channel]]

const entries = <T extends string>(record: Record<T, string>) => Object.entries(record) as [T, string][]

const FIELDS = [
  { key: "who", title: "Nom, adresse ou domaine", hint: "Léa, studio-lumen.fr" },
  { key: "words", title: "Contient les mots", hint: "devis" },
  { key: "without", title: "Sans les mots", hint: "facture" },
] as const

/** Tous les critères. Les mêmes pour filtrer la liste et pour composer une vue. */
export function CriteriaForm({ criteria, onChange }: Edit) {
  const { labels } = useMail()
  const id = useId()
  const set = (patch: Partial<Criteria>) => onChange({ ...criteria, ...patch })
  const chosen = criteria.labels ?? []
  const own = labels.filter((l) => l.type === "user")
  return (
    <div className="flex flex-col gap-5">
      <Group title="État">
        <Pill pressed={Boolean(criteria.unread)} onPressedChange={(on) => set({ unread: on || undefined })}>Non lus</Pill>
        <Pill pressed={Boolean(criteria.starred)} onPressedChange={(on) => set({ starred: on || undefined })}>Favoris</Pill>
        <Pill pressed={Boolean(criteria.files)} onPressedChange={(on) => set({ files: on || undefined })}>Pièce jointe</Pill>
      </Group>
      <OneOf title="Réponse" options={entries(TURNS)} value={criteria.turn} onPick={(turn) => set({ turn })} />
      <OneOf title="Type" options={KIND_CHOICES} value={criteria.kind} onPick={(kind) => set({ kind })} />
      <OneOf title="Date" options={entries(Object.fromEntries(Object.entries(PERIODS).map(([key, { title }]) => [key, title])) as Record<keyof typeof PERIODS, string>)} value={criteria.period} onPick={(period) => set({ period })} />
      {own.length ? (
        <Group title="Libellés">
          {own.map((label) => (
            <Pill
              key={label.id}
              pressed={chosen.includes(label.id)}
              onPressedChange={(on) => set({ labels: on ? [...chosen, label.id] : chosen.filter((l) => l !== label.id) })}
              className="max-w-full"
            >
              <LabelDot label={label} className="size-2.5" /><span className="truncate">{label.name}</span>
            </Pill>
          ))}
        </Group>
      ) : null}
      {FIELDS.map(({ key, title, hint }) => (
        <div key={key} className="flex flex-col gap-2">
          <Label htmlFor={`${id}-${key}`}>{title}</Label>
          <Input
            id={`${id}-${key}`}
            value={criteria[key] ?? ""}
            onChange={(e) => set({ [key]: e.target.value })}
            placeholder={hint}
            maxLength={200}
            autoCapitalize="none"
            autoComplete="off"
            spellCheck={false}
            enterKeyHint="done"
            className="h-11 mouse:h-9"
          />
        </div>
      ))}
    </div>
  )
}

type PanelProps = Live & { /** Ce que la liste montre avec ces critères. */ found: string; none: boolean }

/** Filtrer sans quitter la liste : à côté sur ordinateur, en plein écran au téléphone avec le compte sous les yeux. */
function FilterPanel({ criteria, onChange, found, none }: PanelProps) {
  const { isMobile, saved, openView, saveView, view } = useMail()
  const [open, setOpen] = useState(false)
  const count = readCriteria(criteria, []).length
  const changed = saved ? !sameCriteria(criteria, saved.criteria) : count > 0
  const keep = () => {
    setOpen(false)
    if (!saved) return openView({ scope: view, criteria })
    saveView({ ...saved, criteria: tidy(criteria) })
    onChange(null)
    toast("Vue enregistrée")
  }

  const trigger = (
    <Button
      variant="ghost"
      aria-label={count ? `Filtres, ${count} en cours` : "Filtres"}
      title="Filtres"
      onClick={isMobile ? () => setOpen(true) : undefined}
      className="relative h-9 min-w-9 shrink-0 gap-1.5 rounded-full bg-muted px-2.5 text-muted-foreground before:absolute before:-inset-[5px] hover:text-foreground aria-expanded:bg-accent mouse:h-8 mouse:min-w-8 mouse:px-2"
    >
      <ListFilterIcon aria-hidden className="size-4.5" />
      {count ? <span className="pr-0.5 text-sm font-semibold text-foreground tabular-nums">{count}</span> : null}
    </Button>
  )
  const footer = (
    <>
      {saved
        ? <Button variant="ghost" size="touch" className="text-muted-foreground" disabled={!changed} onClick={() => onChange(null)}>Rétablir</Button>
        : <Button variant="ghost" size="touch" className="text-muted-foreground" disabled={!count} onClick={() => onChange({})}>Effacer</Button>}
      <Button variant="outline" size="touch" className="ml-auto" disabled={!count || !changed} onClick={keep}>
        {saved ? <BookmarkCheckIcon aria-hidden /> : <BookmarkPlusIcon aria-hidden />}
        {saved ? "Garder dans la vue" : "Créer une vue"}
      </Button>
    </>
  )

  if (isMobile) {
    return (
      <>
        {trigger}
        <Dialog open={open} onOpenChange={setOpen}>
          <DialogContent aria-describedby={undefined} onOpenAutoFocus={focusWindow} className="full-screen-mobile flex flex-col gap-0 overflow-hidden p-0">
            <DialogTitle className="flex h-15 shrink-0 items-center px-4 text-lg font-bold flat:h-13">Filtres</DialogTitle>
            <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-4 pt-1 pb-6"><CriteriaForm criteria={criteria} onChange={onChange} /></div>
            <div className="shrink-0 border-t pb-safe">
              <div className="flex flex-col gap-2 px-4 py-3 flat:flex-row-reverse flat:py-2">
                <Button variant={none ? "secondary" : "default"} size="touch" className="flat:min-w-56" onClick={() => setOpen(false)}><span aria-live="polite">{found}</span></Button>
                <div className="flex items-center gap-2 flat:flex-1">{footer}</div>
              </div>
            </div>
          </DialogContent>
        </Dialog>
      </>
    )
  }
  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>{trigger}</PopoverTrigger>
      <PopoverContent align="start" sideOffset={8} aria-label="Filtres" onOpenAutoFocus={focusWindow} className="max-h-(--radix-popover-content-available-height) w-[25rem] max-w-[calc(100vw-1rem)] gap-0 rounded-2xl p-0">
        <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain p-4"><CriteriaForm criteria={criteria} onChange={onChange} /></div>
        <div className="shrink-0 border-t p-3">
          <p aria-live="polite" className="px-3 pb-2 text-sm text-muted-foreground">{found.replace(/^Voir (les )?/, "").replace(/^./, (c) => c.toUpperCase())}</p>
          <div className="flex items-center gap-2">{footer}</div>
        </div>
      </PopoverContent>
    </Popover>
  )
}

/** Les pastilles sous la recherche. Ce qui filtre déjà se voit, et se retire d'un geste. */
export function FilterBar({ criteria, onChange, found, none }: PanelProps) {
  const { labels, saved } = useMail()
  const quick = (id: string) => id === "unread" || (id === "kind" && criteria.kind !== "group")
  const parts = readCriteria(criteria, labels)
  const changed = saved && !sameCriteria(criteria, saved.criteria)
  // Dans une vue, tout ce qui filtre vient en tête, sauf le critère que son nom dit déjà. Ailleurs, les pastilles gardent leur place sous le doigt.
  const others = parts.filter((part) => (saved ? part.text !== saved.name : !quick(part.id)))
  return (
    <div role="group" aria-label="Filtrer les discussions" className="flex items-center gap-1.5">
      <FilterPanel criteria={criteria} onChange={onChange} found={found} none={none} />
      {changed ? (
        <Button variant="outline" onClick={() => onChange(null)} className="relative h-9 shrink-0 gap-1.5 rounded-full px-3 before:absolute before:-inset-y-1 before:inset-x-0 mouse:h-8">
          <RotateCcwIcon aria-hidden className="size-3.5" />Rétablir
        </Button>
      ) : null}
      {others.map((part) => (
        <Button
          key={part.id}
          variant="ghost"
          aria-label={`Retirer le filtre ${part.text}`}
          onClick={() => onChange(part.without)}
          className="relative h-9 max-w-52 shrink-0 gap-1.5 rounded-full bg-primary pr-2.5 pl-3.5 text-primary-foreground before:absolute before:-inset-y-1 before:inset-x-0 hover:bg-primary/90 hover:text-primary-foreground mouse:h-8 dark:bg-foreground dark:text-background dark:hover:bg-foreground/90 dark:hover:text-background"
        >
          <span className="truncate">{part.text}</span><XIcon aria-hidden className="size-3.5" />
        </Button>
      ))}
      {/* Une vue a déjà ses critères : « Tout » n'y voudrait rien dire. */}
      {saved ? null : <Pill pressed={isEmpty(criteria)} onPressedChange={() => onChange({})}>Tout</Pill>}
      {saved && criteria.unread ? null : <Pill pressed={Boolean(criteria.unread)} onPressedChange={(on) => onChange({ ...criteria, unread: on || undefined })}>Non lus</Pill>}
      {(["people", "channel"] as const).filter(() => !saved || !criteria.kind).map((kind) => (
        <Pill key={kind} pressed={criteria.kind === kind} onPressedChange={(on) => onChange({ ...criteria, kind: on ? kind : undefined })}>{KINDS[kind]}</Pill>
      ))}
    </div>
  )
}
