import type { Metadata } from "next"
import Link from "next/link"
import { Lining, OpenEnvelope } from "@/components/mail/lining"
import { Button } from "@/components/ui/button"
import { APP_PATH, SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: `Page introuvable · ${SITE_NAME}` }

export default function NotFound() {
  return (
    <main className="relative flex min-h-dvh items-center justify-center bg-chat p-4">
      <Lining seed="404" />
      <div className="relative flex w-full max-w-md flex-col items-center rounded-3xl bg-background px-6 py-10 text-center shadow-bubble">
        <OpenEnvelope className="w-36" />
        <h1 className="mt-6 text-2xl font-bold tracking-tight">Retour à l&apos;expéditeur</h1>
        <p className="mt-2 max-w-[34ch] text-pretty text-muted-foreground">Cette page n&apos;existe pas, ou plus.</p>
        <div className="mt-6 flex flex-wrap justify-center gap-2.5">
          <Button asChild className="h-11 rounded-xl px-5 text-base"><Link href="/">Page d&apos;accueil</Link></Button>
          <Button asChild variant="outline" className="h-11 rounded-xl px-5 text-base"><Link href={APP_PATH}>Ouvrir ma boîte</Link></Button>
        </div>
      </div>
    </main>
  )
}
