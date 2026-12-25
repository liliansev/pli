import { z } from "zod"

const id = z.string().min(1).max(256).regex(/^[\w-]+$/, "Identifiant invalide")
const ids = z.array(id).max(1000)
export const idSchema = id
/** Les identifiants de pièces jointes Gmail dépassent souvent 400 caractères. */
export const attachmentSchema = z.object({
  id: z.string().min(1).max(4096).regex(/^[\w-]+$/),
  name: z.string().max(500).default("piece-jointe"),
  mime: z.string().max(200).default("application/octet-stream"),
  inline: z.enum(["1"]).optional(),
})

export const threadListSchema = z.object({
  label: id.optional(),
  q: z.string().trim().max(1500).optional(),
  pageToken: z.string().max(200).optional(),
  max: z.coerce.number().int().min(1).max(100).default(25),
})
export const pageSchema = threadListSchema.pick({ pageToken: true })
export const idListSchema = z.object({ ids: z.string().transform((v) => v.split(",").filter(Boolean)).pipe(z.array(id).max(100)) })

export const modifySchema = z
  .object({
    threadIds: ids.default([]),
    messageIds: ids.default([]),
    add: z.array(id).max(50).default([]),
    remove: z.array(id).max(50).default([]),
  })
  .refine((v) => v.threadIds.length + v.messageIds.length > 0, "Aucun message visé")
  .refine((v) => v.add.length + v.remove.length > 0, "Aucun libellé à changer")

export const threadActionSchema = z.object({
  ids: ids.min(1),
  action: z.enum(["trash", "untrash", "delete"]),
  target: z.enum(["threads", "messages"]).default("threads"),
})

const addressSchema = z.object({ name: z.string().max(200).default(""), email: z.email("Adresse invalide") })

export const outgoingSchema = z
  .object({
    to: z.array(addressSchema).max(100).default([]),
    cc: z.array(addressSchema).max(100).default([]),
    bcc: z.array(addressSchema).max(100).default([]),
    subject: z.string().max(998).default(""),
    text: z.string().max(500_000).default(""),
    /** Message auquel on répond : garde le fil côté destinataire. */
    replyToId: id.optional(),
    /** Recopie le message d'origine sous la réponse. */
    quote: z.boolean().default(false),
    forwardId: id.optional(),
    signature: z.boolean().default(false),
    reaction: z.string().max(32).optional(),
    draftId: id.optional(),
  })
export type Outgoing = z.input<typeof outgoingSchema>
export type OutgoingParsed = z.output<typeof outgoingSchema>

export const labelColorSchema = z.object({
  textColor: z.string().regex(/^#[0-9a-f]{6}$/),
  backgroundColor: z.string().regex(/^#[0-9a-f]{6}$/),
})
export const labelSchema = z.object({
  name: z.string().trim().min(1, "Donne un nom au libellé").max(225, "Nom trop long"),
  color: labelColorSchema.optional(),
})

export const vacationSchema = z.object({
  enableAutoReply: z.boolean(),
  responseSubject: z.string().max(500),
  responseBodyPlainText: z.string().max(50_000),
  restrictToContacts: z.boolean(),
  startTime: z.string().regex(/^\d+$/).optional(),
  endTime: z.string().regex(/^\d+$/).optional(),
})
export const signatureSchema = z.object({ email: z.email(), signature: z.string().max(10_000) })

export const filterSchema = z.object({
  criteria: z
    .object({
      from: z.string().trim().max(300).optional(),
      to: z.string().trim().max(300).optional(),
      subject: z.string().trim().max(300).optional(),
      query: z.string().trim().max(300).optional(),
      hasAttachment: z.boolean().optional(),
    })
    .refine((c) => c.from || c.to || c.subject || c.query || c.hasAttachment, "Ajoute au moins un critère"),
  action: z
    .object({ addLabelIds: z.array(id).optional(), removeLabelIds: z.array(id).optional() })
    .refine((a) => a.addLabelIds?.length || a.removeLabelIds?.length, "Choisis au moins une action"),
})
