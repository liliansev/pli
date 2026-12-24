import type { Label, LabelColor } from "@/lib/gmail/types"
import { hash } from "@/lib/hash"

/** Gmail n'accepte que les couleurs de sa propre palette. */
export const LABEL_COLORS: { name: string; color: LabelColor }[] = [
  { name: "Rouge", color: { backgroundColor: "#fb4c2f", textColor: "#ffffff" } },
  { name: "Orange", color: { backgroundColor: "#ffad47", textColor: "#000000" } },
  { name: "Jaune", color: { backgroundColor: "#fad165", textColor: "#000000" } },
  { name: "Vert", color: { backgroundColor: "#16a766", textColor: "#ffffff" } },
  { name: "Menthe", color: { backgroundColor: "#43d692", textColor: "#000000" } },
  { name: "Bleu", color: { backgroundColor: "#4a86e8", textColor: "#ffffff" } },
  { name: "Violet", color: { backgroundColor: "#a479e2", textColor: "#ffffff" } },
  { name: "Rose", color: { backgroundColor: "#f691b3", textColor: "#000000" } },
]

/** Gmail laisse souvent un libellé sans couleur : on lui en donne une, toujours la même. */
export const labelColor = (label: Label): LabelColor => label.color ?? LABEL_COLORS[hash(label.name) % LABEL_COLORS.length].color

/** « Clients/Dupont » est rangé sous « Clients » : seule la fin du nom compte, sauf si le parent n'existe pas. */
export function labelPlace(label: Label, all: Label[]) {
  const parts = label.name.split("/")
  let start = parts.length - 1
  while (start > 0 && !all.some((l) => l.name === parts.slice(0, start).join("/"))) start--
  const depth = parts.slice(1, start + 1).filter((_, i) => all.some((l) => l.name === parts.slice(0, i + 1).join("/"))).length
  return { title: parts.slice(start).join("/"), depth }
}
