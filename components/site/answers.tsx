import { glued } from "@/components/site/exchange"

/** Les questions courtes, posées et répondues à la suite, comme dans une discussion. */
export function Answers({ id, title, items }: { id?: string; title: string; items: [question: string, answer: React.ReactNode][] }) {
  return (
    <section id={id} aria-label={title} className="scroll-mt-10 pb-[var(--spacing-section)]">
      <dl className="grid gap-x-16 gap-y-8 lg:grid-cols-2 lg:gap-y-10">
        {items.map(([question, answer]) => (
          <div key={question} className="flex flex-col gap-2">
            <dt className="ml-auto w-fit max-w-[88%] rounded-[1.375rem] rounded-br-[0.3rem] bg-mine px-5 py-3 text-[1.0625rem] font-semibold text-balance text-mine-foreground shadow-bubble">{glued(question)}</dt>
            <dd className="w-fit max-w-[92%] rounded-[1.375rem] rounded-bl-[0.3rem] bg-bubble px-5 py-3.5 text-[1.0625rem] text-pretty text-bubble-foreground shadow-bubble [&_a]:font-semibold [&_a]:underline [&_a]:underline-offset-4">{answer}</dd>
          </div>
        ))}
      </dl>
    </section>
  )
}
