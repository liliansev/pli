import { CheckIcon } from "lucide-react"
import { Lining } from "@/components/mail/lining"
import { Button } from "@/components/ui/button"
import { BUY_URL, FIXES, MACS, NEWS, PRICE, REFUND, RENEWAL } from "@/lib/offer"
import { MAC_CODE_URL } from "@/lib/site"
import { cn } from "@/lib/utils"

const INCLUDED = [
  "Toutes les fonctions, sans version limitée",
  `Les nouveautés pendant ${NEWS}`,
  `Une licence pour toi, sur ${MACS}`,
  "Une app prête à ouvrir, qui se met à jour toute seule",
  "De l'aide quand tu bloques",
  `Remboursé pendant ${REFUND} si Pli ne te va pas`,
]

const AFTER = [
  ["Ta version reste à toi", "Pli continue de marcher, sans date de fin et sans rien payer."],
  [`Les nouveautés, si tu en veux : ${RENEWAL}`, `Tu reprends ${NEWS} quand une nouveauté te plaît. Rien n'est prélevé tout seul.`],
  ["Les réparations restent gratuites", `Une faille de sécurité, un changement chez Google qui casse l'app : la correction est pour toi, pendant au moins ${FIXES} après l'achat.`],
]

/** L'offre, et ce qui se passe ensuite. Les montants viennent de `lib/offer.ts`. */
export function Offer() {
  return (
    <>
      <div className="grid grid-cols-[minmax(0,1fr)] gap-12 lg:grid-cols-[minmax(0,7fr)_minmax(0,5fr)] lg:gap-16">
        <div className="relative isolate overflow-hidden rounded-[1.75rem] bg-sidebar p-6 text-sidebar-foreground selection:bg-signal selection:text-signal-foreground sm:p-10">
          <Lining seed="donnees" className="-z-10 bg-sidebar-accent/60" />
          <p className="flex flex-wrap items-end gap-x-4 gap-y-2">
            <span className="font-display text-[length:var(--text-price)] leading-[0.85] font-extrabold tracking-[-0.045em] text-sidebar-accent-foreground tabular-nums">{PRICE}</span>
            <span className="text-[length:var(--text-lead)] leading-snug">une seule fois, <br />taxes comprises</span>
          </p>
          <ul className="mt-9 grid gap-x-8 gap-y-4 text-[1.0625rem] sm:grid-cols-2">
            {INCLUDED.map((item) => <li key={item} className="flex gap-3 text-pretty text-sidebar-accent-foreground"><CheckIcon aria-hidden strokeWidth={3} className="mt-1 size-4.5 shrink-0 text-sidebar-primary" /> {item}</li>)}
          </ul>
          {BUY_URL ? <Button asChild className="mt-10 h-14 rounded-2xl bg-signal px-7 text-lg font-semibold text-signal-foreground hover:bg-signal/90 max-sm:w-full"><a href={BUY_URL}>Acheter Pli</a></Button> : null}
          <p className={cn("max-w-[52ch] text-[1.0625rem] text-pretty", BUY_URL ? "mt-5" : "mt-10")}>{BUY_URL ? "Tu paies, tu télécharges, tu connectes ton compte Gmail." : "Pli n'est pas encore en vente : il manque la signature d'Apple et l'accord de Google. On n'a pas de date à te donner."}</p>
        </div>

        <div>
          <h3 className="font-display text-[length:var(--text-question)] leading-tight font-extrabold tracking-tight">Et après {NEWS}&nbsp;?</h3>
          <dl className="mt-6 flex flex-col gap-7 text-[1.0625rem]">
            {AFTER.map(([title, text]) => <div key={title}><dt className="text-[1.1875rem] font-bold text-pretty">{title}</dt><dd className="mt-1 max-w-[50ch] text-pretty">{text}</dd></div>)}
          </dl>
        </div>
      </div>

      <div className="mt-14 grid grid-cols-[minmax(0,1fr)] gap-10 text-[1.0625rem] md:mt-20 md:grid-cols-2 md:gap-16">
        <div>
          <h3 className="font-display text-2xl font-extrabold tracking-tight">Le code est public, alors pourquoi payer&nbsp;?</h3>
          <p className="mt-3 max-w-[56ch] text-pretty">Tu peux lire le code de Pli et assembler l&apos;app toi-même, gratuitement, avec <a href={MAC_CODE_URL} className="font-semibold underline underline-offset-4">le mode d&apos;emploi</a>. Il faut savoir se servir des outils d&apos;Apple et recommencer à chaque version. En payant, tu as l&apos;app prête, les mises à jour et de l&apos;aide. Et tu fais avancer la suite.</p>
        </div>
        <div>
          <h3 className="font-display text-2xl font-extrabold tracking-tight">Ce qu&apos;il te faut</h3>
          <p className="mt-3 max-w-[56ch] text-pretty">Un Mac avec macOS 14 ou plus récent, et une adresse Gmail. Une adresse d&apos;entreprise gérée par Google marche aussi. On n&apos;a essayé Pli que sur macOS 27 pour l&apos;instant.</p>
        </div>
      </div>
    </>
  )
}
