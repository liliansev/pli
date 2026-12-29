import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { BUY_URL } from "@/lib/offer"
import { PUBLISHER, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"

/** Le cachet de l'icône, à plat : une enveloppe, son rabat et le point qui la ferme. */
export function Mark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 36 36" aria-hidden className={cn("size-8", className)}>
      <rect width="36" height="36" rx="9" fill="currentColor" />
      <path d="M0 8.5 14.5 19.500M36 8.5 21.5 19.500" fill="none" stroke="var(--mark-line)" strokeWidth="2.500" />
      <circle cx="18" cy="20" r="5.750" fill="var(--mark-line)" />
    </svg>
  )
}

const LINKS = [["/#finir", "Fonctions"], ["/#donnees", "Tes données"], ["/#prix", "Prix"], ["/#questions", "Questions"]] as const

export function SiteHeader({ className }: { className?: string }) {
  return (
    <header className={cn("relative z-10 pt-safe", className)}>
      <div className="mx-auto flex h-18 max-w-7xl items-center gap-2 edge-5 md:edge-8">
      <Link href="/" className="flex h-11 items-center gap-2.5 rounded-lg font-display text-2xl font-extrabold tracking-tight [--mark-line:var(--signal)]"><Mark /> {SITE_NAME}</Link>
      <nav aria-label="Site" className="ml-auto hidden md:block">
        <ul className="flex">
          {LINKS.map(([href, title]) => <li key={href}><Link href={href} className="flex h-11 items-center rounded-lg px-3.5 font-medium underline-offset-4 hover:underline">{title}</Link></li>)}
        </ul>
      </nav>
      {BUY_URL ? <a href={BUY_URL} className="-mr-3.5 ml-auto flex h-11 items-center rounded-lg px-3.5 font-bold underline decoration-2 underline-offset-4 hover:decoration-4 md:ml-0">Acheter</a> : null}
      </div>
    </header>
  )
}

export function SiteFooter() {
  return (
    <footer className="relative bg-sidebar text-sidebar-foreground">
      <Lining seed="pli" className="bg-sidebar-accent/60" />
      <div className="relative mx-auto flex max-w-7xl flex-col gap-8 edge-5 pt-12 pb-[calc(3rem+env(safe-area-inset-bottom))] md:flex-row md:items-end md:justify-between md:edge-8">
        <div>
          <p className="flex items-center gap-2.5 font-display text-2xl font-extrabold tracking-tight text-sidebar-primary [--mark-line:var(--sidebar)]"><Mark /> {SITE_NAME}</p>
          <p className="mt-3 max-w-[46ch] text-sm text-pretty">{PUBLISHER ? `Proposé par ${PUBLISHER}. ` : ""}App Mac au code public, sous licence AGPL-3.0. {SITE_NAME} est indépendant de Google. Gmail et Google Workspace sont des marques de Google LLC.</p>
        </div>
        <ul className="flex shrink-0 gap-x-1 text-sm font-medium max-md:-ml-3 max-sm:grid max-sm:grid-cols-[auto_auto] max-sm:justify-start">
          {([["/confidentialite", "Confidentialité"], ["/conditions", "Conditions"], ...(PUBLISHER ? [["/conditions#mentions", "Mentions légales"] as const] : []), [REPO_URL, "GitHub"]] as const).map(([href, title]) => (
            <li key={href}><Link href={href} className="flex h-11 items-center rounded-lg px-3 underline-offset-4 hover:text-sidebar-accent-foreground hover:underline">{title}</Link></li>
          ))}
        </ul>
      </div>
    </footer>
  )
}
