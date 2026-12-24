"use client"

import { useMemo } from "react"
import { useQueries } from "@tanstack/react-query"
import { ArchiveIcon, EllipsisIcon, InboxIcon, PencilLineIcon, SearchIcon, TagIcon, Trash2Icon, XIcon } from "lucide-react"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { DropdownMenu, DropdownMenuContent, DropdownMenuTrigger } from "@/components/ui/dropdown-menu"
import { Skeleton } from "@/components/ui/skeleton"
import { FileRow, Pictures, isPicture } from "@/components/mail/attachments"
import { MailAvatar } from "@/components/mail/avatar"
import { subjectOf } from "@/components/mail/composer"
import { useMail } from "@/components/mail/context"
import { MenuItems } from "@/components/mail/menu"
import { LabelDot } from "@/components/mail/sidebar"
import { threadQuery } from "@/hooks/use-mailbox"
import type { Address } from "@/lib/gmail/types"
import type { Conversation, ConversationKind } from "@/lib/mail/conversations"
import { listDate } from "@/lib/mail/dates"
import { displayName } from "@/lib/mail/format"

const LATEST = 15

type Props = {
  conversation?: Conversation
  kind: ConversationKind
  title: string
  people: Address[]
  onClose: () => void
  onSearch: (text: string) => void
}

export function InfoPanel({ conversation, kind, title, people, onClose, onSearch }: Props) {
  const { labels, actions, openLabels, compose, view } = useMail()
  const threads = useMemo(() => conversation?.threads.toReversed() ?? [], [conversation])
  const details = useQueries({ queries: threads.slice(0, LATEST).map((t) => threadQuery(t.id)) })
  const files = details.flatMap((d) => d.data?.messages ?? []).toSorted((a, b) => b.date - a.date).flatMap((m) => m.attachments.filter((f) => !f.inline))
  const loading = details.some((d) => d.isPending)
  const own = labels.filter((l) => l.type === "user" && conversation?.labelIds.includes(l.id))
  const pictures = files.filter(isPicture)
  const documents = files.filter((f) => !isPicture(f))
  const elsewhere = view === "TRASH" || view === "SPAM"

  return (
    <div className="flex h-full min-h-0 flex-col bg-background pt-safe pr-[env(safe-area-inset-right)] max-sm:pl-[env(safe-area-inset-left)]">
      <div className="flex h-16 shrink-0 items-center justify-between pr-2 pl-4">
        <h2 className="text-base font-bold">Infos</h2>
        <Button variant="ghost" size="icon-touch" aria-label="Fermer les infos" onClick={onClose}><XIcon /></Button>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain pb-8">
        <div className="flex flex-col items-center px-4 pb-5 text-center">
          <MailAvatar kind={kind} people={people} className="size-20 text-2xl" />
          <p className="mt-3 text-lg font-bold text-balance">{title}</p>
          {kind === "group" || kind === "self" ? null : <p className="text-sm wrap-anywhere text-muted-foreground select-all">{people[0]?.email}</p>}
          <div className="mt-4 flex gap-2">
            {people.length ? <Button variant="outline" size="touch" onClick={() => compose({ to: people })}><PencilLineIcon aria-hidden /> Écrire</Button> : null}
            {people.length ? (
              <Button variant="outline" size="touch" onClick={() => onSearch(kind === "group" ? people.map((p) => `{from:${p.email} to:${p.email}}`).join(" ") : `{from:${people[0].email} to:${people[0].email}} `)}>
                <SearchIcon aria-hidden /> Chercher
              </Button>
            ) : null}
          </div>
        </div>

        {kind === "group" ? (
          <Section title={`${people.length} personnes et toi`}>
            <ul>
              {people.map((p) => (
                <li key={p.email} className="flex min-h-13 items-center gap-3 px-4">
                  <MailAvatar kind="person" people={[p]} className="size-9 text-sm" />
                  <span className="min-w-0"><span className="block truncate text-sm font-medium">{displayName(p)}</span><span className="block truncate text-sm text-muted-foreground">{p.email}</span></span>
                </li>
              ))}
            </ul>
          </Section>
        ) : null}

        {conversation && !elsewhere ? (
          <Section title="Libellés" action={<Button variant="ghost" className="h-11 text-sm mouse:h-8" onClick={() => openLabels(conversation.threads)}>Modifier</Button>}>
            {own.length ? (
              <ul className="flex flex-wrap gap-1.5 px-4">
                {own.map((label) => (
                  <li key={label.id}><Badge variant="secondary" className="h-7 gap-1.5 px-2.5 text-sm font-medium"><LabelDot label={label} className="size-2.5" /> {label.name}</Badge></li>
                ))}
              </ul>
            ) : <p className="px-4 text-sm text-muted-foreground">Aucun libellé sur cette discussion.</p>}
          </Section>
        ) : null}

        <Section title={threads.length > 1 ? `${threads.length} sujets` : "Sujet"}>
          <ul>
            {threads.map((t) => {
              const last = t.messages[t.messages.length - 1]
              const inbox = t.messages.some((m) => m.labelIds.includes("INBOX"))
              return (
                <li key={t.id} className="flex min-h-14 items-center gap-2 pr-2 pl-4">
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium">{subjectOf(t)}</span>
                    <span className="block truncate text-sm text-muted-foreground">
                      {t.messages.length} message{t.messages.length > 1 ? "s" : ""} · {listDate(last.date)}{inbox || elsewhere ? "" : " · archivé"}
                    </span>
                  </span>
                  {elsewhere ? null : (
                    <DropdownMenu>
                      <DropdownMenuTrigger asChild><Button variant="ghost" size="icon-touch" aria-label={`Actions du sujet ${subjectOf(t)}`}><EllipsisIcon /></Button></DropdownMenuTrigger>
                      <DropdownMenuContent align="end">
                        <MenuItems
                          kind="dropdown"
                          groups={[
                            [
                              inbox
                                ? { label: "Archiver ce sujet", icon: ArchiveIcon, onSelect: () => actions.archive([t]) }
                                : { label: "Remettre dans Discussions", icon: InboxIcon, onSelect: () => actions.unarchive([t]) },
                              { label: "Libellés du sujet…", icon: TagIcon, onSelect: () => openLabels([t]) },
                            ],
                            [{ label: "Mettre ce sujet à la corbeille", icon: Trash2Icon, destructive: true, onSelect: () => void actions.trash([t]) }],
                          ]}
                        />
                      </DropdownMenuContent>
                    </DropdownMenu>
                  )}
                </li>
              )
            })}
          </ul>
        </Section>

        <Section title="Fichiers">
          <div className="flex flex-col gap-2 px-4">
            {pictures.length ? <Pictures files={pictures} /> : null}
            {documents.map((file) => <FileRow key={`${file.messageId}-${file.id}`} file={file} className="bg-muted hover:bg-accent" />)}
            {loading ? <Skeleton className="h-14 rounded-xl" /> : files.length ? null : <p className="text-sm text-muted-foreground">Les pièces jointes échangées s&apos;afficheront ici.</p>}
          </div>
        </Section>
      </div>
    </div>
  )
}

function Section({ title, action, children }: { title: string; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="border-t py-3">
      <div className="mb-1 flex min-h-9 items-center justify-between pr-2 pl-4"><h3 className="text-sm font-semibold">{title}</h3>{action}</div>
      {children}
    </section>
  )
}
