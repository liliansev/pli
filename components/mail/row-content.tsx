import { CheckIcon, Rows2Icon, Rows3Icon, TextAlignJustifyIcon, type LucideIcon } from "lucide-react"
import { MailAvatar } from "@/components/mail/avatar"
import type { Address } from "@/lib/gmail/types"
import type { ConversationKind } from "@/lib/mail/conversations"
import type { Density } from "@/lib/store"
import { cn } from "@/lib/utils"

/** Les trois affichages de la liste, les mêmes que dans l'app Mac. */
export const DENSITIES: { id: Density; title: string; text: string; icon: LucideIcon }[] = [
  { id: "comfort", title: "Confort", text: "Grand et aéré", icon: Rows2Icon },
  { id: "compact", title: "Compact", text: "Plus de discussions", icon: Rows3Icon },
  { id: "zen", title: "Zen", text: "Une ligne, sans avatar", icon: TextAlignJustifyIcon },
]

/** Hauteur d'une ligne, et place gardée tant qu'elle est hors de l'écran. Au doigt, jamais moins de 44 px. */
export const ROW_HEIGHT: Record<Density, string> = { comfort: "h-21", compact: "h-14", zen: "h-11 mouse:h-9" }
export const ROW_PLACE: Record<Density, string> = {
  comfort: "[contain-intrinsic-size:auto_84px]",
  compact: "[contain-intrinsic-size:auto_56px]",
  zen: "[contain-intrinsic-size:auto_44px]",
}

type Props = {
  density: Density
  kind: ConversationKind
  people: Address[]
  name: React.ReactNode
  date: React.ReactNode
  subject: React.ReactNode
  preview: React.ReactNode
  /** Un brouillon en cours passe avant le sujet quand il n'y a qu'une ligne. */
  urgent?: boolean
  labels?: React.ReactNode
  star?: React.ReactNode
  unread?: React.ReactNode
  selected?: boolean
  /** Au survol, le bouton Archiver prend la place de ce qui est à droite. */
  covered?: boolean
}

export function RowContent({ density, kind, people, name, date, subject, preview, urgent, labels, star, unread, selected, covered }: Props) {
  const strong = Boolean(unread)
  const gone = covered && "pointer-fine:group-hover/swipe:hidden"

  if (density === "zen") {
    return (
      <>
        <span className="flex w-4 shrink-0 justify-center">
          {selected ? <CheckIcon aria-hidden className="size-4 text-primary" strokeWidth={3} /> : strong ? <span aria-hidden className="size-2 rounded-full bg-signal" /> : null}
        </span>
        <span className={cn("w-[38%] max-w-44 shrink-0 truncate text-[0.9375rem]", strong ? "font-bold" : "font-medium")}>{name}</span>
        <span className={cn("min-w-0 flex-1 truncate text-sm", strong && !urgent ? "text-foreground" : "text-muted-foreground")}>{urgent ? preview : subject}</span>
        <span className={cn("flex shrink-0 items-center gap-1.5", gone)}>{star}{date}</span>
        {strong ? <span className="sr-only">{unread}</span> : null}
        {covered ? <span aria-hidden className="hidden w-7 shrink-0 pointer-fine:group-hover/swipe:block" /> : null}
      </>
    )
  }

  const compact = density === "compact"
  const marks = <span className={cn("flex shrink-0 items-center gap-1.5", gone)}>{labels}{star}{unread}</span>
  return (
    <>
      <span className="relative">
        <MailAvatar kind={kind} people={people} className={compact ? cn("size-9", kind !== "group" && "text-sm") : undefined} />
        {selected ? (
          <span className="absolute inset-0 flex items-center justify-center rounded-full bg-primary text-primary-foreground">
            <CheckIcon className={compact ? "size-5" : "size-6"} aria-hidden />
          </span>
        ) : null}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="flex items-baseline gap-2">
          <span className={cn("min-w-0 flex-1 truncate text-[0.9375rem]", compact ? "leading-5" : "leading-6", strong ? "font-bold" : "font-medium")}>{name}</span>
          {date}
        </span>
        {compact ? null : <span className={cn("truncate text-sm leading-5", strong ? "font-semibold" : "text-foreground/85")}>{subject}</span>}
        <span className={cn("flex items-center gap-1.5", covered && "pointer-fine:group-hover/swipe:pr-10")}>
          <span className="min-w-0 flex-1 truncate text-sm leading-5 text-muted-foreground">
            {compact && !urgent ? <><span className={strong ? "font-semibold text-foreground" : "text-foreground/85"}>{subject}</span>{"\u2002"}</> : null}
            {preview}
          </span>
          {marks}
        </span>
      </span>
    </>
  )
}
