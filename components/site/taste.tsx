"use client"

import { useState } from "react"
import Image from "next/image"
import { Choices } from "@/components/site/choices"

const THEMES = [["postal", "Postal"], ["sapin", "Sapin"], ["figue", "Figue"]] as const
const LISTS = [["comfort", "Confort"], ["compact", "Compact"], ["zen", "Zen"]] as const
const LIGHTS = [["light", "Clair"], ["dark", "Sombre"]] as const

type Id<T extends readonly (readonly [string, string])[]> = T[number][0]
const title = (list: readonly (readonly [string, string])[], id: string) => list.find(([key]) => key === id)?.[1]

/** Les réglages d'apparence de l'app Mac. Chaque combinaison est une vraie capture, dans `public/mac`. */
export function Taste() {
  const [theme, setTheme] = useState<Id<typeof THEMES>>("sapin")
  const [list, setList] = useState<Id<typeof LISTS>>("compact")
  const [light, setLight] = useState<Id<typeof LIGHTS>>("light")
  return (
    <figure>
      <div className="flex flex-col gap-x-8 gap-y-4 sm:flex-row sm:flex-wrap">
        <Row title="Thème"><Choices label="Thème" value={theme} options={THEMES} onChange={setTheme} /></Row>
        <Row title="Liste"><Choices label="Affichage de la liste" value={list} options={LISTS} onChange={setList} /></Row>
        <Row title="Lumière"><Choices label="Clair ou sombre" value={light} options={LIGHTS} onChange={setLight} /></Row>
      </div>
      {/* Au téléphone, on cadre la colonne et la liste : c'est là que les choix se voient. */}
      <div className="mt-6 overflow-hidden rounded-xl shadow-2xl shadow-[oklch(0.2_0_0/0.3)] max-md:aspect-[4/5] md:mt-8 md:rounded-2xl">
        <Image src={`/mac/${theme}-${light}-${list}.webp`} width={1800} height={1325} sizes="(min-width: 1280px) 1216px, (min-width: 768px) 95vw, 170vw" alt={`Boîte de démonstration de Pli 2 sur Mac avec le thème « ${title(THEMES, theme)} », la liste « ${title(LISTS, list)} » et le mode « ${title(LIGHTS, light)} ».`} className="size-full object-cover object-left-top" />
      </div>
    </figure>
  )
}

function Row({ title, children }: { title: string; children: React.ReactNode }) {
  return <div className="flex flex-col items-start gap-1.5"><p aria-hidden className="pl-1 text-[0.9375rem] font-semibold">{title}</p>{children}</div>
}
