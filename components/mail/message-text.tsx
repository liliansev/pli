import type { Segment } from "@/lib/mail/body"
import { cn } from "@/lib/utils"

export function MessageText({ segments, className }: { segments: Segment[]; className?: string }) {
  return (
    <p className={cn("wrap-anywhere whitespace-pre-wrap", className)}>
      {segments.map(({ text, href, bold, italic, strike }, i) => {
        const style = cn(bold && "font-bold", italic && "italic", strike && "line-through")
        return href ? (
          <a key={i} href={href} target="_blank" rel="noopener noreferrer" className={cn("underline decoration-current/40 underline-offset-3 hover:decoration-current", style)}>{text}</a>
        ) : style ? <span key={i} className={style}>{text}</span> : text
      })}
    </p>
  )
}
