import { Fragment } from "react"

/** Sur ce site, c'est le visiteur qui parle en jaune : chaque section répond à une question. */
export function Question({ id, lines }: { id?: string; /** Une entrée par ligne, pour que la bulle épouse le texte. */ lines: string[] }) {
  return (
    <div className="flex justify-end">
      <h2 id={id} className="scroll-mt-24 rounded-[1.75rem] rounded-br-md bg-mine px-6 py-4 font-display text-[length:var(--text-question)] leading-[1.12] font-bold tracking-tight whitespace-nowrap text-mine-foreground shadow-bubble md:px-8 md:py-5">
        {lines.map((line, i) => <Fragment key={line}>{i ? <>{" "}<br /></> : null}{line}</Fragment>)}
      </h2>
    </div>
  )
}
