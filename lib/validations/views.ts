import { z } from "zod"

/** Ce qu'on peut demander à une discussion. Tout est facultatif, et tout se cumule. */
export const criteriaSchema = z.object({
  kind: z.enum(["people", "group", "channel"]).optional(),
  /** Qui a écrit en dernier : « answer » attend ma réponse, « waiting » attend la leur. */
  turn: z.enum(["answer", "waiting"]).optional(),
  unread: z.literal(true).optional(),
  starred: z.literal(true).optional(),
  files: z.literal(true).optional(),
  /** Au moins un de ces libellés. */
  labels: z.array(z.string().max(256)).max(50).optional(),
  period: z.enum(["1d", "7d", "30d", "3m", "old1m", "old1y"]).optional(),
  /** Noms, adresses ou domaines, séparés par des virgules. */
  who: z.string().max(200).optional(),
  words: z.string().max(200).optional(),
  without: z.string().max(200).optional(),
})
export type Criteria = z.infer<typeof criteriaSchema>

export const savedViewSchema = z.object({
  id: z.string().regex(/^vue-[\w-]+$/),
  name: z.string().trim().min(1, "Donne un nom à la vue").max(60, "Nom trop long"),
  /** Le dossier où chercher : « ALL » pour toute la boîte, sinon un dossier ou un libellé. */
  scope: z.string().min(1).max(256),
  criteria: criteriaSchema,
})
export type SavedView = z.infer<typeof savedViewSchema>
