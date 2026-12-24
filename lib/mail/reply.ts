import type { Address, Message, MessageMeta } from "@/lib/gmail/types"

/** Destinataires d'une réponse, comme « Répondre à tous » (ou à l'expéditeur seul). */
export function replyRecipients(message: MessageMeta | Message, mine: Set<string>, all = true): { to: Address[]; cc: Address[] } {
  const seen = new Set(mine)
  const unique = (list: Address[]) => list.filter((a) => !seen.has(a.email) && Boolean(seen.add(a.email)))
  if (mine.has(message.from.email)) {
    const to = unique(message.to)
    return { to: to.length || message.cc.length ? to : message.to, cc: unique(message.cc) }
  }
  const replyTo = "replyTo" in message ? message.replyTo : []
  const to = unique(replyTo.length ? replyTo : [message.from])
  return { to: to.length ? to : [message.from], cc: all ? unique([...message.to, ...message.cc]) : [] }
}

/** Google refuse les réactions sur les listes et au-delà de 20 destinataires. */
export const canReact = (message: Message) =>
  !message.bulk && !message.reaction && Boolean(message.rfcId) && message.to.length + message.cc.length <= 20
