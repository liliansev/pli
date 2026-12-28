import { cn } from "@/lib/utils"

/** Le point d'interrogation ne part jamais seul à la ligne, et « e-mail » ne se coupe pas en deux. */
export const glued = (text: string) => text.replace(/ (?=[?!:;»])/g, "\u00a0").replace(/« /g, "«\u00a0").replace(/e-mail/g, "e\u2060-\u2060mail")

/** Tête de section : le visiteur demande, en jaune à droite ; le site répond, en grand à gauche. */
export function Exchange({ id, question, answer, className, children }: { id: string; question: string; answer: React.ReactNode; className?: string; /** Une ou deux phrases sous la réponse. */ children?: React.ReactNode }) {
  return (
    <header className={cn("flex flex-col", className)}>
      <p className="ml-auto w-fit rounded-[1.5rem] bg-mine px-5 py-3 text-[length:var(--text-lead)] font-semibold text-mine-foreground shadow-bubble md:px-6">{glued(question)}</p>
      <h2 id={id} className="mt-7 scroll-mt-32 font-display text-[length:var(--text-answer)] leading-[1.02] font-extrabold tracking-[-0.03em] text-balance md:mt-1">{answer}</h2>
      {children ? <p className="mt-5 max-w-[56ch] text-[length:var(--text-lead)] leading-normal text-pretty">{children}</p> : null}
    </header>
  )
}
