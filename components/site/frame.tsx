import Link from "next/link"
import { Lining } from "@/components/mail/lining"
import { googleReady } from "@/lib/env"
import { APP_PATH, PUBLISHER, REPO_URL, SITE_NAME } from "@/lib/site"
import { cn } from "@/lib/utils"

export function Mark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 40 34" aria-hidden className={cn("h-7 w-auto", className)}>
      <path d="M0 8a8 8 0 0 1 8-8h24a8 8 0 0 1 8 8v15a8 8 0 0 1-8 8H14l-9 7V31a8 8 0 0 1-5-8z" fill="currentColor" transform="scale(1 .88)" />
      <path d="M5 7.500l12 9a5 5 0 0 0 6 0l12-9" fill="none" stroke="var(--mark-line)" strokeWidth="3.400" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  )
}

const LINKS = [["/#gestes", "Ce qu'on y fait"], ["/#mac", "App Mac"], ["/#donnees", "Tes données"], ["/tarifs", "Tarifs"]] as const

export function SiteHeader({ current, className }: { /** Page ouverte, marquée dans le menu. */ current?: string; className?: string }) {
  return (
    <header className={cn("relative z-10 pt-safe", className)}>
      <div className="mx-auto flex h-18 max-w-6xl items-center gap-2 edge-5 md:edge-8">
      <Link href="/" className="flex h-11 items-center gap-2.5 rounded-lg font-display text-2xl font-extrabold tracking-tight [--mark-line:var(--signal)]"><Mark /> {SITE_NAME}</Link>
      <nav aria-label="Site" className="ml-auto hidden md:block">
        <ul className="flex">
          {LINKS.map(([href, title]) => <li key={href}><Link href={href} aria-current={href === current ? "page" : undefined} className="flex h-11 items-center rounded-lg px-3.5 font-medium decoration-2 underline-offset-4 hover:underline aria-[current]:font-bold aria-[current]:underline">{title}</Link></li>)}
          <li className="max-lg:hidden"><a href={REPO_URL} className="flex h-11 items-center rounded-lg px-3.5 font-medium underline-offset-4 hover:underline">Code source</a></li>
        </ul>
      </nav>
      {googleReady
        ? <Link href={APP_PATH} className="-mr-3.5 ml-auto flex h-11 items-center rounded-lg px-3.5 font-bold underline decoration-2 underline-offset-4 hover:decoration-4 md:ml-0">Se connecter</Link>
        : <Link href="/tarifs" className="-mr-3.5 ml-auto flex h-11 items-center rounded-lg px-3.5 font-bold underline decoration-2 underline-offset-4 md:hidden">Tarifs</Link>}
      </div>
    </header>
  )
}

export function SiteFooter() {
  return (
    <footer className="relative bg-sidebar text-sidebar-foreground">
      <Lining seed="pli" className="bg-sidebar-accent/60" />
      <div className="relative mx-auto flex max-w-6xl flex-col gap-8 edge-5 pt-12 pb-[calc(3rem+env(safe-area-inset-bottom))] md:flex-row md:items-end md:justify-between md:edge-8">
        <div>
          <p className="flex items-center gap-2.5 font-display text-2xl font-extrabold tracking-tight text-sidebar-primary [--mark-line:var(--sidebar)]"><Mark /> {SITE_NAME}</p>
          <p className="mt-3 max-w-[46ch] text-sm text-pretty">{PUBLISHER ? `Proposé par ${PUBLISHER}. ` : ""}Logiciel libre sous licence AGPL-3.0. {SITE_NAME} est indépendant de Google. Gmail et Google Workspace sont des marques de Google LLC.</p>
        </div>
        <ul className="flex shrink-0 flex-wrap gap-x-1 text-sm font-medium max-md:-ml-3">
          {([["/tarifs", "Tarifs"], ["/confidentialite", "Confidentialité"], ["/conditions", "Conditions"], [REPO_URL, "GitHub"]] as const).map(([href, title]) => (
            <li key={href}><Link href={href} className="flex h-11 items-center rounded-lg px-3 underline-offset-4 hover:text-sidebar-accent-foreground hover:underline">{title}</Link></li>
          ))}
        </ul>
      </div>
    </footer>
  )
}
