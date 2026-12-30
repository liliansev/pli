"use client"

import { Fragment } from "react"
import type { LucideIcon } from "lucide-react"
import { ContextMenuItem, ContextMenuSeparator } from "@/components/ui/context-menu"
import { DropdownMenuItem, DropdownMenuSeparator } from "@/components/ui/dropdown-menu"

export type MenuEntry = { label: string; icon: LucideIcon; onSelect: () => void; destructive?: boolean; /** Le choix en cours, dans un groupe où un seul vaut. */ current?: boolean }
/** Les groupes vides ou absents disparaissent avec leur séparateur. */
export type MenuGroups = (MenuEntry | false | undefined)[][]

/** Les mêmes actions, au clic droit, à l'appui long ou au bouton. */
export function MenuItems({ groups, kind }: { groups: MenuGroups; kind: "context" | "dropdown" }) {
  const Item = kind === "context" ? ContextMenuItem : DropdownMenuItem
  const Separator = kind === "context" ? ContextMenuSeparator : DropdownMenuSeparator
  return groups
    .map((group) => group.filter((entry): entry is MenuEntry => Boolean(entry)))
    .filter((group) => group.length)
    .map((group, i) => (
      <Fragment key={group[0].label}>
        {i ? <Separator /> : null}
        {group.map(({ label, icon: Icon, onSelect, destructive, current }) => (
          <Item key={label} variant={destructive ? "destructive" : "default"} onSelect={onSelect} aria-current={current || undefined} className="gap-2.5 px-2 py-1.5">
            <Icon aria-hidden />
            {label}
          </Item>
        ))}
      </Fragment>
    ))
}
