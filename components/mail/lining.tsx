import { cn } from "@/lib/utils"
import { hash } from "@/lib/hash"

/** Doublures d'enveloppes de sécurité : chaque correspondant garde la sienne. */
const PATTERNS = [
  // Croisillons
  { size: 18, body: '<path d="M0 0l18 18M18 0L0 18" stroke="#000" stroke-width="1.100"/>' },
  // Vagues
  { size: 28, body: '<path d="M0 7q7-7 14 0t14 0M0 21q7-7 14 0t14 0" fill="none" stroke="#000" stroke-width="1.300"/>' },
  // Anneaux
  { size: 24, body: '<circle cx="12" cy="12" r="7" fill="none" stroke="#000" stroke-width="1.200"/><circle cx="0" cy="0" r="7" fill="none" stroke="#000" stroke-width="1.200"/><circle cx="24" cy="0" r="7" fill="none" stroke="#000" stroke-width="1.200"/><circle cx="0" cy="24" r="7" fill="none" stroke="#000" stroke-width="1.200"/><circle cx="24" cy="24" r="7" fill="none" stroke="#000" stroke-width="1.200"/>' },
  // Chevrons
  { size: 24, body: '<path d="M0 6l6 6 6-6 6 6 6-6M0 18l6 6 6-6 6 6 6-6" fill="none" stroke="#000" stroke-width="1.300"/>' },
  // Tirets tissés
  { size: 20, body: '<path d="M2 5h8M15 0v0M15 11v8M2 15h0M5 11M10 15" stroke="#000" stroke-width="1.500" stroke-linecap="round"/>' },
  // Écailles
  { size: 24, body: '<path d="M0 0a12 12 0 0 0 24 0M-12 12a12 12 0 0 0 24 0M12 12a12 12 0 0 0 24 0" fill="none" stroke="#000" stroke-width="1.200"/>' },
].map(({ size, body }) => {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">${body}</svg>`
  return { url: `url("data:image/svg+xml,${encodeURIComponent(svg)}")`, size }
})

export function Lining({ seed, className }: { seed: string; className?: string }) {
  const { url, size } = PATTERNS[hash(seed) % PATTERNS.length]
  return (
    <div
      aria-hidden
      className={cn("pointer-events-none absolute inset-0 bg-(--lining)", className)}
      style={{ maskImage: url, WebkitMaskImage: url, maskSize: `${size}px`, WebkitMaskSize: `${size}px` }}
    />
  )
}

/** Enveloppe ouverte des états vides : la doublure se voit sous le rabat. */
export function OpenEnvelope({ seed = "pli", className }: { seed?: string; className?: string }) {
  return (
    <div aria-hidden className={cn("relative aspect-[5/4] w-44", className)}>
      <div className="absolute inset-x-0 top-0 h-[62%] bg-primary/15 [clip-path:polygon(50%_0,100%_78%,100%_100%,0_100%,0_78%)] dark:bg-primary/20">
        <Lining seed={seed} className="bg-primary/45" />
      </div>
      <div className="absolute inset-x-[9%] top-[24%] h-[60%] rounded-lg bg-mine shadow-bubble" />
      <div className="absolute inset-x-0 bottom-0 h-[52%] rounded-b-2xl bg-secondary [clip-path:polygon(0_0,50%_58%,100%_0,100%_100%,0_100%)]" />
    </div>
  )
}
