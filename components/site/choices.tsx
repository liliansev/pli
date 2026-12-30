import { ToggleGroup, ToggleGroupItem } from "@/components/ui/toggle-group"
import { cn } from "@/lib/utils"

/** Un choix parmi deux ou trois, en encre postale. */
export function Choices<T extends string>({ label, value, options, onChange, className }: { label: string; value: T; options: readonly (readonly [id: T, title: string])[]; onChange: (value: T) => void; className?: string }) {
  return (
    <ToggleGroup type="single" value={value} onValueChange={(next) => next && onChange(next as T)} aria-label={label} spacing={1} className={cn("max-w-full rounded-full bg-signal-foreground/10 p-1", className)}>
      {options.map(([id, title]) => (
        <ToggleGroupItem key={id} value={id} className="h-11 rounded-full px-4 text-[0.9375rem] font-semibold text-signal-foreground hover:bg-signal-foreground/10 hover:text-signal-foreground max-[22.5rem]:px-3 max-[22.5rem]:text-sm data-[state=on]:bg-signal-foreground data-[state=on]:text-signal data-[state=on]:hover:bg-signal-foreground">{title}</ToggleGroupItem>
      ))}
    </ToggleGroup>
  )
}
