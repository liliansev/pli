import type { Metadata, Viewport } from "next"
import { Wix_Madefor_Display, Wix_Madefor_Text } from "next/font/google"
import { Providers } from "@/components/providers"
import { env } from "@/lib/env"
import { SITE_DESCRIPTION, SITE_NAME } from "@/lib/site"
import "./globals.css"

const madefor = Wix_Madefor_Text({ subsets: ["latin", "latin-ext"], variable: "--font-madefor" })
const display = Wix_Madefor_Display({ subsets: ["latin", "latin-ext"], variable: "--font-madefor-display", weight: ["700", "800"] })

export const metadata: Metadata = {
  metadataBase: new URL(env.BETTER_AUTH_URL ?? "http://localhost:3000"),
  title: SITE_NAME,
  description: SITE_DESCRIPTION,
  applicationName: SITE_NAME,
  openGraph: { type: "website", locale: "fr_FR", siteName: SITE_NAME },
  twitter: { card: "summary_large_image" },
  appleWebApp: { capable: true, title: SITE_NAME, statusBarStyle: "default" },
  formatDetection: { telephone: false, email: false, address: false, date: false },
}

export const viewport: Viewport = {
  viewportFit: "cover",
  interactiveWidget: "resizes-content",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#fcfdff" },
    { media: "(prefers-color-scheme: dark)", color: "#121824" },
  ],
}

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="fr" className={`${madefor.variable} ${display.variable}`} suppressHydrationWarning>
      <body>
        <Providers>{children}</Providers>
      </body>
    </html>
  )
}
