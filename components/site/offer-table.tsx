import { CRITERIA, OFFERS } from "@/lib/offers"

/** Comparaison ligne par ligne. Au téléphone, chaque critère devient un bloc qui rappelle le nom de l'offre. */
export function OfferTable() {
  return (
    <table className="w-full table-fixed text-left text-[1.0625rem] max-md:block">
      <caption className="sr-only">Les trois offres, critère par critère</caption>
      <thead className="max-md:sr-only">
        <tr>
          <td className="w-[18%]" />
          {OFFERS.map((o) => <th key={o.id} scope="col" className="px-4 pb-5 align-bottom font-display text-2xl font-extrabold tracking-tight">{o.name}</th>)}
        </tr>
      </thead>
      <tbody className="max-md:block">
        {CRITERIA.map((name) => (
          <tr key={name} className="border-t max-md:block max-md:py-5">
            <th scope="row" className="py-5 pr-4 align-top font-bold max-md:block max-md:pt-0 max-md:pb-2 max-md:font-display max-md:text-xl">{name}</th>
            {OFFERS.map((o) => (
              <td key={o.id} className="px-4 py-5 align-top text-pretty max-md:grid max-md:grid-cols-[6rem_minmax(0,1fr)] max-md:gap-3 max-md:px-0 max-md:py-1.5">
                <span aria-hidden className="text-muted-foreground md:hidden">{o.name}</span><span>{o.details[name]}</span>
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  )
}
