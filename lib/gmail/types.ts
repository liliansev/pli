export type Address = { name: string; email: string }

export type Attachment = {
  id: string
  messageId: string
  name: string
  mime: string
  size: number
  cid?: string
  inline: boolean
}

/** Ce qu'il faut d'un message pour dessiner la liste. */
export type MessageMeta = {
  id: string
  threadId: string
  labelIds: string[]
  date: number
  from: Address
  to: Address[]
  cc: Address[]
  subject: string
  snippet: string
  /** Newsletter, notification ou envoi automatique. */
  bulk: boolean
}

export type Message = MessageMeta & {
  bcc: Address[]
  replyTo: Address[]
  rfcId: string
  inReplyTo: string
  text: string
  html: string
  attachments: Attachment[]
  reaction?: string
  unsubscribe?: { url?: string; mailto?: string }
}

/** `historyId` change à chaque modification du fil : c'est lui qui dit si la copie locale est à jour. */
export type ThreadRef = { id: string; historyId?: string }
/** Un message précis, sans son contenu. */
export type MessageRef = { id: string; threadId: string }
export type ThreadSummary = ThreadRef & { messages: MessageMeta[] }
export type Thread = ThreadRef & { messages: Message[] }

export type LabelColor = { textColor: string; backgroundColor: string }
export type Label = {
  id: string
  name: string
  type: "system" | "user"
  color?: LabelColor
  unread?: number
  /** Nombre de messages, seulement pour les brouillons. */
  total?: number
}

export type Draft = {
  id: string
  message: Message
}
/** Un brouillon dans la liste : le texte et les fichiers ne sont lus qu'à l'ouverture. */
export type DraftSummary = { id: string; message: MessageMeta }

export type SendAs = {
  sendAsEmail: string
  displayName?: string
  signature?: string
  isPrimary?: boolean
  isDefault?: boolean
}

export type Vacation = {
  enableAutoReply: boolean
  responseSubject: string
  responseBodyPlainText: string
  restrictToContacts: boolean
  startTime?: string
  endTime?: string
}

export type FilterRule = {
  id: string
  criteria: { from?: string; to?: string; subject?: string; query?: string; hasAttachment?: boolean }
  action: { addLabelIds?: string[]; removeLabelIds?: string[] }
}

export type Me = { email: string; name: string; historyId: string; aliases: string[]; demo: boolean }

export type SyncResult = { historyId: string; changed: string[]; reset: boolean }

/* --- Formes brutes de l'API Gmail --- */

export type RawPart = {
  partId?: string
  mimeType?: string
  filename?: string
  headers?: { name: string; value: string }[]
  body?: { size?: number; data?: string; attachmentId?: string }
  parts?: RawPart[]
}

export type RawMessage = {
  id: string
  threadId: string
  labelIds?: string[]
  snippet?: string
  historyId?: string
  internalDate?: string
  payload?: RawPart
}

export type RawThread = { id: string; historyId?: string; messages?: RawMessage[] }
