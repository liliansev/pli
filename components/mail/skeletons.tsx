"use client"

import { Skeleton } from "@/components/ui/skeleton"
import { ROW_HEIGHT } from "@/components/mail/row-content"
import { preferences, type Density } from "@/lib/store"
import { cn } from "@/lib/utils"

const WIDTHS = ["w-32", "w-24", "w-40", "w-28", "w-36", "w-24", "w-32", "w-28", "w-40"]

export function RowSkeleton({ density, width = "w-32" }: { density: Density; width?: string }) {
  return (
    <div className={cn("flex items-center gap-3 edge-3", ROW_HEIGHT[density])}>
      {density === "zen" ? null : <Skeleton className={cn("shrink-0 rounded-full", density === "compact" ? "size-9" : "size-12")} />}
      <div className={cn("flex min-w-0 flex-1 gap-2", density === "zen" ? "items-center pl-6" : "flex-col")}>
        <Skeleton className={cn(density === "comfort" ? "h-4" : "h-3.5", width)} />
        <Skeleton className={cn("h-3.5", density === "zen" ? "flex-1" : "w-4/5")} />
      </div>
    </div>
  )
}

export function ListSkeleton() {
  const { density } = preferences.use()
  const count = density === "comfort" ? 1 : 2
  return (
    <div role="status" aria-label="Chargement des discussions" className="flex flex-col">
      {Array.from({ length: count }, () => WIDTHS).flat().map((width, i) => <RowSkeleton key={i} density={density} width={width} />)}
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
