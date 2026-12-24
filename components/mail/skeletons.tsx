import { Skeleton } from "@/components/ui/skeleton"
import { cn } from "@/lib/utils"

const WIDTHS = ["w-32", "w-24", "w-40", "w-28", "w-36", "w-24", "w-32", "w-28", "w-40"]

export function ListSkeleton() {
  return (
    <div role="status" aria-label="Chargement des discussions" className="flex flex-col">
      {WIDTHS.map((width, i) => (
        <div key={i} className="flex h-21 items-center gap-3 edge-3">
          <Skeleton className="size-12 shrink-0 rounded-full" />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <Skeleton className={cn("h-4", width)} />
            <Skeleton className="h-3.5 w-4/5" />
          </div>
        </div>
      ))}
    </div>
  )
}

export function AppSkeleton() {
  return (
    <div className="flex h-dvh">
      <div className="hidden w-18 shrink-0 bg-sidebar duo:block xl:w-60 min-[1800px]:w-72" />
      <div className="flex w-full shrink-0 flex-col pt-safe duo:w-80 duo:border-r lg:w-90 min-[1800px]:w-108">
        {/* Couché, titre et recherche tiennent sur une seule ligne, comme dans la vraie liste. */}
        <div className="flat:flex flat:h-14 flat:items-center flat:gap-3 flat:pr-[calc(0.5rem+env(safe-area-inset-right))] flat:pl-[calc(1rem+env(safe-area-inset-left))]">
          <div className="flex h-16 items-center px-4 flat:contents"><Skeleton className="h-6 w-36" /></div>
          <div className="px-3 pb-13 flat:flex-1 flat:p-0"><Skeleton className="h-11 rounded-full mouse:h-10" /></div>
        </div>
        <div className="min-h-0 flex-1 overflow-hidden"><ListSkeleton /></div>
        <div className="shrink-0 border-t pb-safe duo:hidden"><div className="h-15 flat:h-13" /></div>
      </div>
      <div className="hidden flex-1 bg-chat duo:block" />
    </div>
  )
}
