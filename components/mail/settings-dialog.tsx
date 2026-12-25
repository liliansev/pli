"use client"

import { useState } from "react"
import { useQueryClient } from "@tanstack/react-query"
import { useTheme } from "next-themes"
import { ArrowRightIcon, CheckIcon, FilterIcon, LogOutIcon, PencilIcon, PlaneIcon, PlusIcon, SignatureIcon, SlidersHorizontalIcon, TagIcon, Trash2Icon, UserIcon } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Checkbox } from "@/components/ui/checkbox"
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Skeleton } from "@/components/ui/skeleton"
import { Switch } from "@/components/ui/switch"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { Textarea } from "@/components/ui/textarea"
import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { DENSITIES } from "@/components/mail/row-content"
import { useMail, type SettingsRequest, type SettingsTab } from "@/components/mail/context"
import { LoadError } from "@/components/mail/conversation-list"
import { LabelDot } from "@/components/mail/sidebar"
import { keys, useSettings } from "@/hooks/use-mailbox"
import { useTouch } from "@/hooks/use-media"
import { api, type Settings } from "@/lib/api"
import { closeLibrary } from "@/lib/mail/library"
import { authClient } from "@/lib/auth-client"
import type { FilterRule, Label as MailLabel } from "@/lib/gmail/types"
import { LABEL_COLORS, labelColor } from "@/lib/mail/colors"
import { escapeHtml, htmlToPlain } from "@/lib/mail/format"
import { preferences, type Density } from "@/lib/store"
import { cn } from "@/lib/utils"

const TABS = [
  { id: "general", title: "Général", icon: SlidersHorizontalIcon },
  { id: "signature", title: "Signature", icon: SignatureIcon },
  { id: "vacation", title: "Absence", icon: PlaneIcon },
  { id: "filters", title: "Règles", icon: FilterIcon },
  { id: "labels", title: "Libellés", icon: TagIcon },
  { id: "account", title: "Compte", icon: UserIcon },
] as const

const fail = (error: unknown, fallback: string) => toast.error(error instanceof Error ? error.message : fallback)

export function SettingsDialog({ request, onClose }: { request: SettingsRequest | null; onClose: () => void }) {
  return (
    <Dialog open={Boolean(request)} onOpenChange={(open) => !open && onClose()}>
      <DialogContent aria-describedby={undefined} className="full-screen-mobile flex flex-col gap-0 overflow-hidden p-0 sm:max-w-3xl duo:h-[min(40rem,86dvh)]">
        <DialogTitle className="flex h-15 shrink-0 items-center px-4 flat:h-13 text-lg font-bold duo:px-6">Réglages</DialogTitle>
        {request ? <SettingsTabs request={request} /> : null}
      </DialogContent>
    </Dialog>
  )
}

function SettingsTabs({ request }: { request: SettingsRequest }) {
  const [tab, setTab] = useState<SettingsTab>(request.tab)
  // Changer d'onglet ne jette pas une réponse d'absence ou une signature en cours.
  const [seen, setSeen] = useState<SettingsTab[]>([request.tab])
  const kept = (id: SettingsTab) => ({ value: id, forceMount: seen.includes(id) || undefined, className: "data-[state=inactive]:hidden" }) as const
  return (
    <Tabs value={tab} onValueChange={(v) => { setTab(v as SettingsTab); setSeen((all) => [...all, v as SettingsTab]) }} className="min-h-0 flex-1 gap-0 data-horizontal:flex-col duo:data-horizontal:flex-row">
      <TabsList className="grid h-auto! w-full shrink-0 grid-cols-3 gap-1 rounded-none flat:grid-cols-6 border-b bg-transparent px-3 pb-2 duo:flex duo:h-full! duo:justify-start duo:w-48 duo:flex-col duo:border-0 duo:pt-1">
        {TABS.map(({ id, title, icon: Icon }) => (
          <TabsTrigger
            key={id}
            value={id}
            className="h-11 flex-none gap-2 rounded-xl border-0 px-2 duo:gap-2.5 duo:px-3.5 text-muted-foreground shadow-none! after:hidden data-active:bg-accent data-active:text-accent-foreground mouse:h-10 duo:w-full duo:justify-start dark:data-active:bg-accent"
          >
            <Icon aria-hidden /> {title}
          </TabsTrigger>
        ))}
      </TabsList>
      <div className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-contain px-4 pt-4 pb-[calc(env(safe-area-inset-bottom)+1.5rem)] duo:px-6 duo:pt-2 duo:pb-6">
        <TabsContent value="general"><General /></TabsContent>
        <TabsContent {...kept("signature")}><WithSettings>{(s) => <Signature settings={s} />}</WithSettings></TabsContent>
        <TabsContent {...kept("vacation")}><WithSettings>{(s) => <VacationForm key={JSON.stringify(s.vacation)} settings={s} />}</WithSettings></TabsContent>
        <TabsContent value="filters"><WithSettings>{(s) => <Filters settings={s} from={request.filterFrom} />}</WithSettings></TabsContent>
        <TabsContent value="labels"><Labels /></TabsContent>
        <TabsContent value="account"><Account /></TabsContent>
      </div>
    </Tabs>
  )
}

function WithSettings({ children }: { children: (settings: Settings) => React.ReactNode }) {
  const settings = useSettings()
  if (settings.data) return children(settings.data)
  if (settings.isError) return <LoadError message={settings.error.message} onRetry={() => void settings.refetch()} />
  return <div role="status" aria-label="Chargement des réglages" className="flex flex-col gap-4"><Skeleton className="h-6 w-48" /><Skeleton className="h-32" /><Skeleton className="h-10 w-32" /></div>
}

function Line({ id, title, text, children }: { id: string; title: string; text?: string; children: React.ReactNode }) {
  return (
    <div className="flex min-h-16 flex-wrap items-center justify-between gap-x-4 gap-y-2 border-b py-3 last:border-0">
      <div className="min-w-0 flex-[1_1_12rem]">
        <Label htmlFor={id} className="text-[0.9375rem] leading-snug font-medium">{title}</Label>
        {text ? <p id={`${id}-help`} className="mt-0.5 text-sm text-pretty text-muted-foreground">{text}</p> : null}
      </div>
      <div className="shrink-0">{children}</div>
    </div>
  )
}

function Choice({ id, value, onChange, options }: { id: string; value: string; onChange: (value: string) => void; options: [string, string][] }) {
  return (
    <Select value={value} onValueChange={onChange}>
      <SelectTrigger id={id} className="h-11! min-w-36 mouse:h-9!"><SelectValue /></SelectTrigger>
      <SelectContent align="end">{options.map(([v, title]) => <SelectItem key={v} value={v}>{title}</SelectItem>)}</SelectContent>
    </Select>
  )
}

function General() {
  const prefs = preferences.use()
  const { theme = "system", setTheme } = useTheme()
  const { close } = useMail()
  const touch = useTouch()
  const set = (patch: Partial<typeof prefs>) => preferences.set((p) => ({ ...p, ...patch }))
  const setNotifications = async (on: boolean) => {
    if (!on) return set({ notifications: false })
    if (!("Notification" in window)) return void toast.error("Ton navigateur ne gère pas les notifications. Sur iPhone, ajoute d'abord l'app à l'écran d'accueil.")
    const permission = await Notification.requestPermission()
    if (permission === "granted") set({ notifications: true })
    else toast.error("Les notifications sont bloquées dans les réglages de ton navigateur.")
  }
  return (
    <div>
      <Line id="theme" title="Apparence"><Choice id="theme" value={theme} onChange={setTheme} options={[["system", "Automatique"], ["light", "Claire"], ["dark", "Sombre"]]} /></Line>
      <DensityChoice value={prefs.density} onChange={(density) => set({ density })} />
      <Line id="grouping" title="Regrouper les discussions" text="Par personne, comme une messagerie. Par sujet, comme Gmail.">
        <Choice id="grouping" value={prefs.grouping} onChange={(v) => { close(); set({ grouping: v as "person" | "subject" }) }} options={[["person", "Par personne"], ["subject", "Par sujet"]]} />
      </Line>
      <Line id="undo" title="Délai pour annuler un envoi"><Choice id="undo" value={String(prefs.undoSeconds)} onChange={(v) => set({ undoSeconds: Number(v) })} options={[["0", "Aucun"], ["5", "5 secondes"], ["10", "10 secondes"], ["30", "30 secondes"]]} /></Line>
      {touch ? null : <Line id="enter" title="Entrée envoie le message" text="Sur ordinateur. Maj + Entrée passe à la ligne."><Switch id="enter" checked={prefs.enterSends} onCheckedChange={(enterSends) => set({ enterSends })} /></Line>}
      <Line id="images" title="Bloquer les images distantes" text="Empêche les expéditeurs de savoir que tu as ouvert leur e-mail."><Switch id="images" checked={prefs.blockImages} onCheckedChange={(blockImages) => set({ blockImages })} /></Line>
      <Line id="notifications" title="Notifications" text="Tant que l'app est ouverte dans un onglet."><Switch id="notifications" checked={prefs.notifications} onCheckedChange={(on) => void setNotifications(on)} /></Line>
      {touch ? (
        <div className="py-3">
          <p className="text-[0.9375rem] leading-snug font-medium">Gestes dans la liste</p>
          <p className="mt-0.5 text-sm text-pretty text-muted-foreground">Glisse une discussion vers la gauche pour l&apos;archiver, vers la droite pour la marquer lue ou non lue. Garde le doigt dessus pour les autres actions.</p>
        </div>
      ) : null}
    </div>
  )
}

/** On choisit sur une image de la liste, comme dans l'app Mac. */
function DensityChoice({ value, onChange }: { value: Density; onChange: (value: Density) => void }) {
  return (
    <div className="border-b py-3">
      <p id="density" className="text-[0.9375rem] leading-snug font-medium">Liste des discussions</p>
      <ToggleGroup type="single" value={value} onValueChange={(v) => v && onChange(v as Density)} aria-labelledby="density" spacing={2} className="mt-3 grid w-full grid-cols-3 items-stretch">
        {DENSITIES.map(({ id, title, text }) => (
          <ToggleGroupItem key={id} value={id} className="group/density flex h-auto min-w-0 flex-col items-stretch justify-start gap-2 rounded-2xl p-1.5 pb-2.5 whitespace-normal hover:bg-muted data-[state=on]:bg-accent data-[state=on]:text-accent-foreground">
            <DensityPicture density={id} />
            <span className="px-0.5 text-center">
              <span className="block text-[0.9375rem] leading-5 group-data-[state=on]/density:font-semibold">{title}</span>
              <span className="block text-xs leading-4 font-normal text-balance text-muted-foreground">{text}</span>
            </span>
          </ToggleGroupItem>
        ))}
      </ToggleGroup>
    </div>
  )
}

const PICTURE: Record<Density, { rows: number; gap: string; face: string }> = {
  comfort: { rows: 3, gap: "gap-2.5", face: "size-5" },
  compact: { rows: 5, gap: "gap-1.5", face: "size-3" },
  zen: { rows: 7, gap: "gap-2", face: "" },
}

function DensityPicture({ density }: { density: Density }) {
  const { rows, gap, face } = PICTURE[density]
  return (
    <span aria-hidden className={cn("flex h-22 flex-col overflow-hidden rounded-xl border-2 border-border bg-background px-2 pt-2.5 group-data-[state=on]/density:border-primary", gap)}>
      {Array.from({ length: rows }, (_, i) => (
        <span key={i} className="flex shrink-0 items-center gap-1.5">
          {face ? <span className={cn("tint shrink-0 rounded-full", face)} style={{ "--hue": (i * 95) % 360 } as React.CSSProperties} /> : null}
          {density === "zen" ? (
            <><span className="h-1 w-1/3 rounded-full bg-foreground/75" /><span className="h-1 flex-1 rounded-full bg-muted-foreground/40" /></>
          ) : (
            <span className={cn("flex flex-1 flex-col", density === "comfort" ? "gap-1" : "gap-0.75")}>
              <span className={cn("rounded-full bg-foreground/75", density === "comfort" ? "h-1" : "h-0.75")} style={{ width: `${50 + ((i * 17) % 30)}%` }} />
              <span className={cn("rounded-full bg-muted-foreground/40", density === "comfort" ? "h-1" : "h-0.75")} />
              {density === "comfort" ? <span className="h-1 w-3/4 rounded-full bg-muted-foreground/40" /> : null}
            </span>
          )}
        </span>
      ))}
    </span>
  )
}

function Signature({ settings }: { settings: Settings }) {
  const client = useQueryClient()
  const { signReplies } = preferences.use()
  const [email, setEmail] = useState((settings.sendAs.find((s) => s.isDefault) ?? settings.sendAs[0])?.sendAsEmail ?? "")
  const current = settings.sendAs.find((s) => s.sendAsEmail === email)?.signature ?? ""
  const [edited, setEdited] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState(false)
  const text = edited[email] ?? htmlToPlain(current)
  const styled = /<(img|table|a|b|strong|span|font)\b/i.test(current)

  const save = async () => {
    setBusy(true)
    try {
      await api.saveSignature({ email, signature: escapeHtml(text.trim()).replace(/\n/g, "<br>") })
      await client.invalidateQueries({ queryKey: keys.settings })
      toast("Signature enregistrée dans Gmail")
    } catch (error) {
      fail(error, "La signature n'a pas pu être enregistrée.")
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="flex flex-col gap-4">
      {settings.sendAs.length > 1 ? (
        <div className="flex flex-col gap-2"><Label htmlFor="alias">Adresse</Label><Choice id="alias" value={email} onChange={setEmail} options={settings.sendAs.map((s) => [s.sendAsEmail, s.sendAsEmail])} /></div>
      ) : null}
      <div className="flex flex-col gap-2">
        <Label htmlFor="signature">Signature</Label>
        <Textarea id="signature" className="min-h-36" value={text} onChange={(e) => setEdited((c) => ({ ...c, [email]: e.target.value }))} aria-describedby={styled ? "signature-warning" : undefined} />
        {styled ? <p id="signature-warning" className="text-sm text-pretty text-muted-foreground">Ta signature actuelle contient une mise en forme. L&apos;enregistrer ici la remplace par du texte simple.</p> : null}
      </div>
      <Button size="touch" className="self-start" disabled={busy || text === htmlToPlain(current)} onClick={() => void save()}>{busy ? "Enregistrement…" : "Enregistrer"}</Button>
      <div className="mt-2 border-t">
        <Line id="sign-replies" title="Signer aussi les réponses" text="Un nouveau sujet est toujours signé. Dans une discussion, la signature alourdit chaque bulle.">
          <Switch id="sign-replies" checked={signReplies} onCheckedChange={(on) => preferences.set((p) => ({ ...p, signReplies: on }))} />
        </Line>
      </div>
    </div>
  )
}

const DAY = 86_400_000
const toDay = (ms?: string, shift = 0) => {
  if (!ms) return ""
  const d = new Date(Number(ms) + shift)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`
}

/**
 * iOS donne à un champ de date sa propre largeur, qui déborde de la colonne, et n'écrit rien quand il est vide.
 * On lui retire son habillage, et un mot dit quoi faire.
 */
function DateInput(props: Omit<React.ComponentProps<typeof Input>, "type" | "className">) {
  return (
    <span className="relative block min-w-0">
      <Input type="date" {...props} className="flex h-11 appearance-none items-center text-left mouse:h-9 [&::-webkit-date-and-time-value]:min-h-[1.5em] [&::-webkit-date-and-time-value]:text-left" />
      {props.value ? null : <span aria-hidden className="pointer-events-none absolute inset-y-0 left-2.5 hidden items-center text-base text-muted-foreground supports-[-webkit-touch-callout:none]:flex">Choisir</span>}
    </span>
  )
}

function VacationForm({ settings }: { settings: Settings }) {
  const client = useQueryClient()
  const { vacation } = settings
  const [on, setOn] = useState(vacation.enableAutoReply)
  const [subject, setSubject] = useState(vacation.responseSubject)
  const [text, setText] = useState(vacation.responseBodyPlainText)
  const [contacts, setContacts] = useState(vacation.restrictToContacts)
  const [start, setStart] = useState(toDay(vacation.startTime))
  // Gmail s'arrête au début du jour indiqué ; on affiche le dernier jour d'absence, plus parlant.
  const [end, setEnd] = useState(toDay(vacation.endTime, -DAY / 2))
  const [busy, setBusy] = useState(false)
  const wrongDates = Boolean(start && end && end < start)
  const changed = on !== vacation.enableAutoReply || subject !== vacation.responseSubject || text !== vacation.responseBodyPlainText
    || contacts !== vacation.restrictToContacts || start !== toDay(vacation.startTime) || end !== toDay(vacation.endTime, -DAY / 2)
  const silent = on && !text.trim() && !subject.trim()

  const save = async () => {
    setBusy(true)
    const last = end ? new Date(`${end}T00:00:00`) : null
    last?.setDate(last.getDate() + 1)
    const next = {
      enableAutoReply: on, responseSubject: subject, responseBodyPlainText: text, restrictToContacts: contacts,
      startTime: start ? String(new Date(`${start}T00:00:00`).getTime()) : undefined,
      endTime: last ? String(last.getTime()) : undefined,
    }
    try {
      await api.saveVacation(next)
      // Une lecture partie avant l'enregistrement ne doit pas ramener l'ancienne réponse.
      await client.cancelQueries({ queryKey: keys.settings })
      client.setQueryData<Settings>(keys.settings, (known) => known && { ...known, vacation: next })
      toast(on ? "Réponse d'absence activée" : "Réponse d'absence désactivée")
    } catch (error) {
      fail(error, "La réponse d'absence n'a pas pu être enregistrée.")
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="flex flex-col gap-4">
      <Line id="vacation" title="Répondre automatiquement" text="Gmail répond une fois par personne, tous les 4 jours au plus."><Switch id="vacation" checked={on} onCheckedChange={setOn} /></Line>
      <div className="grid grid-cols-2 gap-3">
        <div className="flex min-w-0 flex-col gap-2"><Label htmlFor="start">Premier jour</Label><DateInput id="start" value={start} onChange={(e) => setStart(e.target.value)} /></div>
        <div className="flex min-w-0 flex-col gap-2"><Label htmlFor="end">Dernier jour</Label><DateInput id="end" value={end} min={start} aria-invalid={wrongDates} onChange={(e) => setEnd(e.target.value)} /></div>
      </div>
      {wrongDates ? <p role="alert" className="text-sm text-destructive">Le dernier jour doit suivre le premier.</p> : null}
      <div className="flex flex-col gap-2"><Label htmlFor="vacation-subject">Objet</Label><Input id="vacation-subject" value={subject} onChange={(e) => setSubject(e.target.value)} className="h-11 mouse:h-9" /></div>
      <div className="flex flex-col gap-2"><Label htmlFor="vacation-text">Message</Label><Textarea id="vacation-text" className="min-h-32" value={text} onChange={(e) => setText(e.target.value)} /></div>
      <Label className="min-h-11 gap-3 font-normal"><Checkbox checked={contacts} onCheckedChange={(v) => setContacts(v === true)} /> Répondre seulement à mes contacts</Label>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Button size="touch" disabled={busy || wrongDates || silent || !changed} onClick={() => void save()}>{busy ? "Enregistrement…" : "Enregistrer"}</Button>
        <p role="status" className="text-sm text-muted-foreground">{busy || !changed ? null : silent ? "Écris un objet ou un message." : "Pas encore enregistré."}</p>
      </div>
    </div>
  )
}

const ACTIONS = [
  { id: "archive", title: "Ne pas afficher dans Discussions", remove: "INBOX" },
  { id: "read", title: "Marquer comme lu", remove: "UNREAD" },
  { id: "star", title: "Ajouter aux favoris", add: "STARRED" },
  { id: "trash", title: "Mettre à la corbeille", add: "TRASH" },
  { id: "safe", title: "Ne jamais classer en spam", remove: "SPAM" },
] as const

function describe({ criteria, action }: FilterRule, labels: MailLabel[]) {
  const when = [
    criteria.from && `de ${criteria.from}`, criteria.to && `à ${criteria.to}`, criteria.subject && `objet « ${criteria.subject} »`,
    criteria.query && `contient « ${criteria.query} »`, criteria.hasAttachment && "avec pièce jointe",
  ].filter(Boolean).join(", ")
  const then = [
    ...ACTIONS.filter((a) => ("remove" in a ? action.removeLabelIds?.includes(a.remove) : action.addLabelIds?.includes(a.add))).map((a) => a.title.toLowerCase()),
    ...(action.addLabelIds ?? []).flatMap((id) => labels.find((l) => l.id === id && l.type === "user")?.name ?? []).map((n) => `libellé « ${n} »`),
  ].join(", ")
  return { when: when || "Critère créé dans Gmail", then: then || "Action créée dans Gmail" }
}

function Filters({ settings, from }: { settings: Settings; from?: string }) {
  const { labels, confirm } = useMail()
  const client = useQueryClient()
  const own = labels.filter((l) => l.type === "user")
  const [creating, setCreating] = useState(Boolean(from))
  const [criteria, setCriteria] = useState({ from: from ?? "", subject: "", query: "", hasAttachment: false })
  const [checked, setChecked] = useState<string[]>([])
  const [label, setLabel] = useState("none")
  const [busy, setBusy] = useState(false)
  const ready = (criteria.from.trim() || criteria.subject.trim() || criteria.query.trim() || criteria.hasAttachment) && (checked.length || label !== "none")

  const save = async () => {
    setBusy(true)
    const picked = ACTIONS.filter((a) => checked.includes(a.id))
    const add = [...picked.flatMap((a) => ("add" in a ? [a.add as string] : [])), ...(label === "none" ? [] : [label])]
    const remove = picked.flatMap((a) => ("remove" in a ? [a.remove as string] : []))
    try {
      await api.createFilter({
        criteria: {
          from: criteria.from.trim() || undefined, subject: criteria.subject.trim() || undefined, query: criteria.query.trim() || undefined,
          hasAttachment: criteria.hasAttachment || undefined,
        },
        action: { addLabelIds: add.length ? add : undefined, removeLabelIds: remove.length ? remove : undefined },
      })
      await client.invalidateQueries({ queryKey: keys.settings })
      setCreating(false)
      setCriteria({ from: "", subject: "", query: "", hasAttachment: false })
      setChecked([])
      setLabel("none")
      toast("Règle créée. Elle s'applique aux prochains messages.")
    } catch (error) {
      fail(error, "La règle n'a pas pu être créée.")
    } finally {
      setBusy(false)
    }
  }
  const remove = async (id: string) => {
    try {
      await api.deleteFilter(id)
      await client.invalidateQueries({ queryKey: keys.settings })
      toast("Règle supprimée")
    } catch (error) {
      fail(error, "La règle n'a pas pu être supprimée.")
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <p className="max-w-[60ch] text-sm text-pretty text-muted-foreground">Une règle range les nouveaux messages dès leur arrivée, même quand l&apos;app est fermée. Ce sont les filtres de ton compte Gmail.</p>
      {creating ? (
        <form className="flex flex-col gap-4 rounded-2xl bg-muted p-4" onSubmit={(e) => { e.preventDefault(); void save() }}>
          <p className="font-semibold">Quand un message arrive</p>
          {([["from", "De", "nom@exemple.fr"], ["subject", "Objet", "facture"], ["query", "Contient les mots", "livraison"]] as const).map(([key, title, hint]) => (
            <div key={key} className="flex flex-col gap-2">
              <Label htmlFor={`filter-${key}`}>{title}</Label>
              <Input id={`filter-${key}`} placeholder={hint} value={criteria[key]} onChange={(e) => setCriteria((c) => ({ ...c, [key]: e.target.value }))} className="h-11 bg-background mouse:h-9" />
            </div>
          ))}
          <Label className="min-h-11 gap-3 font-normal mouse:min-h-9"><Checkbox checked={criteria.hasAttachment} onCheckedChange={(v) => setCriteria((c) => ({ ...c, hasAttachment: v === true }))} className="bg-background" /> Pièce jointe</Label>
          <p className="border-t pt-4 font-semibold">Faire ceci</p>
          <div className="flex flex-col">
            {ACTIONS.map((a) => (
              <Label key={a.id} className="min-h-11 gap-3 font-normal mouse:min-h-9"><Checkbox checked={checked.includes(a.id)} onCheckedChange={(v) => setChecked((c) => (v === true ? [...c, a.id] : c.filter((x) => x !== a.id)))} className="bg-background" /> {a.title}</Label>
            ))}
          </div>
          {own.length ? (
            <div className="flex flex-col gap-2">
              <Label htmlFor="filter-label">Ajouter un libellé</Label>
              <Select value={label} onValueChange={setLabel}>
                <SelectTrigger id="filter-label" className="h-11! w-full bg-background mouse:h-9!"><SelectValue /></SelectTrigger>
                <SelectContent><SelectItem value="none">Aucun</SelectItem>{own.map((l) => <SelectItem key={l.id} value={l.id}>{l.name}</SelectItem>)}</SelectContent>
              </Select>
            </div>
          ) : null}
          <div className="flex gap-2">
            <Button type="submit" size="touch" disabled={!ready || busy}>{busy ? "Création…" : "Créer la règle"}</Button>
            <Button type="button" variant="ghost" size="touch" onClick={() => setCreating(false)}>Annuler</Button>
          </div>
        </form>
      ) : (
        <Button variant="outline" size="touch" className="self-start" onClick={() => setCreating(true)}><PlusIcon aria-hidden /> Nouvelle règle</Button>
      )}
      {settings.filters.length ? (
        <ul>
          {settings.filters.map((rule) => {
            const { when, then } = describe(rule, labels)
            return (
              <li key={rule.id} className="flex min-h-16 items-center gap-3 border-b py-2 last:border-0">
                <span className="min-w-0 flex-1 text-sm">
                  <span className="block font-medium wrap-anywhere first-letter:uppercase">{when}</span>
                  <span className="mt-0.5 flex items-start gap-1.5 text-muted-foreground"><ArrowRightIcon aria-hidden className="mt-0.5 size-4 shrink-0" />{then}</span>
                </span>
                <Button
                  variant="ghost"
                  size="icon-touch"
                  aria-label={`Supprimer la règle : ${when}`}
                  onClick={() => confirm({ title: "Supprimer cette règle ?", description: `Les prochains messages (${when}) ne seront plus rangés tout seuls. Ceux déjà rangés ne bougent pas.`, action: "Supprimer la règle", onConfirm: () => void remove(rule.id) })}
                >
                  <Trash2Icon />
                </Button>
              </li>
            )
          })}
        </ul>
      ) : creating ? null : <p className="text-sm text-muted-foreground">Aucune règle pour l&apos;instant.</p>}
    </div>
  )
}

function Labels() {
  const { labels } = useMail()
  const own = labels.filter((l) => l.type === "user")
  const [editing, setEditing] = useState<string | null>(null)
  return (
    <div className="flex flex-col gap-4">
      <LabelForm key={`new-${own.length}`} />
      {own.length ? (
        <ul>
          {own.map((label) => (
            <li key={label.id} className="border-b last:border-0">
              {editing === label.id ? <div className="py-3"><LabelForm label={label} onDone={() => setEditing(null)} /></div> : <LabelLine label={label} onEdit={() => setEditing(label.id)} />}
            </li>
          ))}
        </ul>
      ) : <p className="text-sm text-muted-foreground">Crée ton premier libellé : un client, un projet, « À payer »…</p>}
    </div>
  )
}

function LabelLine({ label, onEdit }: { label: MailLabel; onEdit: () => void }) {
  const { confirm, place, setView } = useMail()
  const client = useQueryClient()
  const remove = async () => {
    try {
      await api.deleteLabel(label.id)
      if (place === label.id) setView("INBOX")
      await client.invalidateQueries({ queryKey: keys.labels })
      toast("Libellé supprimé")
    } catch (error) {
      fail(error, "Le libellé n'a pas pu être supprimé.")
    }
  }
  return (
    <div className="flex min-h-13 items-center gap-3">
      <LabelDot label={label} /><span className="min-w-0 flex-1 truncate font-medium">{label.name}</span>
      <Button variant="ghost" size="icon-touch" aria-label={`Modifier ${label.name}`} onClick={onEdit}><PencilIcon /></Button>
      <Button
        variant="ghost"
        size="icon-touch"
        aria-label={`Supprimer ${label.name}`}
        onClick={() => confirm({ title: `Supprimer « ${label.name} » ?`, description: "Le libellé disparaît de Gmail et de tous les messages. Les messages, eux, restent.", action: "Supprimer le libellé", onConfirm: () => void remove() })}
      >
        <Trash2Icon />
      </Button>
    </div>
  )
}

function LabelForm({ label, onDone }: { label?: MailLabel; onDone?: () => void }) {
  const client = useQueryClient()
  const [name, setName] = useState(label?.name ?? "")
  const [color, setColor] = useState(label ? labelColor(label) : LABEL_COLORS[5].color)
  const [busy, setBusy] = useState(false)
  const id = label ? `label-${label.id}` : "label-new"
  const save = async () => {
    setBusy(true)
    try {
      if (label) await api.updateLabel(label.id, { name: name.trim(), color })
      else await api.createLabel({ name: name.trim(), color })
      await client.invalidateQueries({ queryKey: keys.labels })
      if (!label) setName("")
      onDone?.()
    } catch (error) {
      fail(error, "Le libellé n'a pas pu être enregistré.")
    } finally {
      setBusy(false)
    }
  }
  return (
    <form className="flex flex-col gap-3" onSubmit={(e) => { e.preventDefault(); if (name.trim()) void save() }}>
      <Label htmlFor={id}>{label ? "Nom" : "Nouveau libellé"}</Label>
      <div className="flex flex-wrap gap-2">
        <Input id={id} value={name} onChange={(e) => setName(e.target.value)} placeholder="Nom du libellé" autoFocus={Boolean(label)} className="h-11 min-w-0 flex-[1_1_11rem] mouse:h-9" />
        <Button type="submit" size="touch" disabled={!name.trim() || busy}>{label ? "Enregistrer" : "Créer"}</Button>
        {onDone ? <Button type="button" variant="ghost" size="touch" onClick={onDone}>Annuler</Button> : null}
      </div>
      <div role="radiogroup" aria-label="Couleur" className="-mx-1.5 flex flex-wrap">
        {LABEL_COLORS.map(({ name: title, color: value }) => {
          const on = color.backgroundColor === value.backgroundColor
          return (
            <button key={title} type="button" role="radio" aria-checked={on} aria-label={title} title={title} onClick={() => setColor(value)} className="flex size-11 items-center justify-center rounded-full mouse:size-9">
              <span className={cn("flex size-7 items-center justify-center rounded-lg ring-1 ring-black/10 transition-transform mouse:size-6", on && "ring-2 ring-foreground ring-offset-2 ring-offset-popover")} style={{ background: value.backgroundColor, color: value.textColor }}>
                {on ? <CheckIcon aria-hidden className="size-4" /> : null}
              </span>
            </button>
          )
        })}
      </div>
    </form>
  )
}

function Account() {
  const { me } = useMail()
  const [busy, setBusy] = useState(false)
  const leave = async () => {
    setBusy(true)
    try {
      if (me.demo) await api.stopDemo()
      else {
        const { error } = await authClient.signOut()
        if (error) throw new Error(error.message)
      }
      await closeLibrary()
      window.location.assign("/")
    } catch (error) {
      fail(error, "La déconnexion n'a pas abouti.")
      setBusy(false)
    }
  }
  return (
    <div className="flex flex-col gap-5">
      <div>
        <p className="text-[0.9375rem] font-semibold">{me.name}</p>
        <p className="text-sm wrap-anywhere text-muted-foreground">{me.email}</p>
        {me.aliases.length > 1 ? <p className="mt-1 text-sm text-muted-foreground">Alias : {me.aliases.filter((a) => a !== me.email).join(", ")}</p> : null}
      </div>
      <p className="max-w-[60ch] text-sm text-pretty text-muted-foreground">
        {me.demo
          ? "Tu es dans la démo : la boîte et les personnes sont fictives, rien ne part sur Internet."
          : "Tes messages restent chez Gmail. L'app les lit à la demande et n'en garde aucune copie sur un serveur."}
      </p>
      <Button variant="outline" size="touch" className="self-start" disabled={busy} onClick={() => void leave()}><LogOutIcon aria-hidden /> {me.demo ? "Quitter la démo" : "Se déconnecter"}</Button>
    </div>
  )
}
