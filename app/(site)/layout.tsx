import { SiteFooter } from "@/components/site/frame"

export default function SiteLayout({ children }: { children: React.ReactNode }) {
  return (
    <div data-site className="light bg-chat text-foreground">
      <a href="#contenu" className="sr-only focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-50 focus:rounded-lg focus:bg-background focus:px-4 focus:py-3 focus:font-semibold">Aller au contenu</a>
      {children}
      <SiteFooter />
    </div>
  )
}
