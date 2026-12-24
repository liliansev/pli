import { Suspense } from "react"
import type { Metadata } from "next"
import { cookies } from "next/headers"
import { MailApp } from "@/components/mail/mail-app"
import { AppSkeleton } from "@/components/mail/skeletons"
import { googleReady } from "@/lib/env"
import { DEMO_COOKIE } from "@/lib/gmail/demo/cookie"
import { SITE_NAME } from "@/lib/site"

export const metadata: Metadata = { title: SITE_NAME, robots: { index: false } }

export default async function Page() {
  // Simple indice pour le premier affichage ; l'accès réel est vérifié par chaque route.
  const jar = await cookies()
  const likelySignedIn = jar.has(DEMO_COOKIE) || jar.getAll().some((c) => c.name.includes("better-auth"))
  return (
    <div data-app>
      <Suspense fallback={<AppSkeleton />}>
        <MailApp googleReady={googleReady} likelySignedIn={likelySignedIn} />
      </Suspense>
    </div>
  )
}
