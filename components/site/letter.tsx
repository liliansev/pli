import { Lining } from "@/components/mail/lining"
import { SiteHeader } from "@/components/site/frame"

/** Page de texte : une lettre posée sur sa doublure. */
export function Letter({ title, intro, date, children }: { title: string; intro: string; date: string; children: React.ReactNode }) {
  return (
    <main id="contenu" className="relative bg-chat">
      <Lining seed={title} />
      <div className="relative bg-signal text-signal-foreground"><SiteHeader /></div>
      <article className="relative mx-auto max-w-3xl edge-3 py-10 md:edge-8 md:py-16">
        <div className="rounded-3xl bg-bubble px-5 py-9 shadow-bubble md:px-12 md:py-14">
          <h1 className="font-display text-[length:var(--text-question)] leading-tight font-extrabold tracking-tight">{title}</h1>
          <p className="mt-4 text-[length:var(--text-lead)] text-pretty">{intro}</p>
          <p className="mt-3 text-sm text-muted-foreground">Mise à jour le {date}</p>
          <div className="mt-4 [&_a]:font-semibold [&_a]:underline [&_a]:underline-offset-4 [&_h2]:mt-10 [&_h2]:mb-2 [&_h2]:font-display [&_h2]:text-xl [&_h2]:font-bold [&_li]:my-1.5 [&_p]:my-3 [&_p]:max-w-[68ch] [&_p]:leading-relaxed [&_ul]:list-disc [&_ul]:pl-5 [&_ul]:marker:text-muted-foreground">{children}</div>
        </div>
      </article>
    </main>
  )
}
