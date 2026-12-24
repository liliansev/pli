import { memo } from "react"
import { BookmarkIcon } from "lucide-react"
import { Avatar, AvatarFallback } from "@/components/ui/avatar"
import type { Address } from "@/lib/gmail/types"
import { hash } from "@/lib/hash"
import type { ConversationKind } from "@/lib/mail/conversations"
import { displayName } from "@/lib/mail/format"
import { cn } from "@/lib/utils"

const HUES = [20, 50, 85, 130, 165, 200, 235, 265, 300, 340]
export const hueOf = (seed: string) => HUES[hash(seed) % HUES.length]

function initials(address: Address) {
  const words = displayName(address).split(/[\s._-]+/).filter((w) => /[\p{L}\p{N}]/u.test(w))
  const letters = words.length > 1 ? [words[0], words[words.length - 1]].map((w) => [...w][0]).join("") : [...(words[0] ?? "?")][0]
  return letters.toUpperCase()
}

/** Rond pour une personne, carré arrondi pour un canal, deux pastilles pour un groupe. */
export const MailAvatar = memo(function MailAvatar({ kind, people, className }: { kind: ConversationKind; people: Address[]; className?: string }) {
  if (kind === "self") {
    return (
      <Avatar className={cn("size-12 after:hidden", className)}>
        <AvatarFallback className="bg-primary text-primary-foreground"><BookmarkIcon className="size-[42%]" aria-hidden /></AvatarFallback>
      </Avatar>
    )
  }
  if (kind === "group" && people.length > 1) {
    return (
      <span aria-hidden className={cn("relative block size-12 shrink-0 text-base", className)}>
        {people.slice(0, 2).map((p, i) => (
          <Avatar
            key={p.email}
            className={cn("absolute size-[64%] after:hidden", i ? "right-0 bottom-0 ring-2 ring-(--row,var(--background))" : "top-0 left-0")}
          >
            <AvatarFallback className="tint text-[0.72em] font-semibold" style={{ "--hue": hueOf(p.email) } as React.CSSProperties}>{initials(p)[0]}</AvatarFallback>
          </Avatar>
        ))}
      </span>
    )
  }
  const person = people[0] ?? { name: "", email: "?" }
  const square = kind === "channel"
  return (
    <Avatar aria-hidden className={cn("size-12 text-base after:hidden", square && "rounded-[28%]", className)}>
      <AvatarFallback
        className={cn("tint text-[0.95em] font-semibold", square && "rounded-[28%]")}
        style={{ "--hue": hueOf(person.email) } as React.CSSProperties}
      >
        {initials(person)}
      </AvatarFallback>
    </Avatar>
  )
})
