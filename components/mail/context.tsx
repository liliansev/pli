"use client"

import { createContext, use, type RefObject } from "react"
import type { MailActions } from "@/hooks/use-mailbox"
import type { Address, DraftSummary, Label, Me, Message, ThreadSummary } from "@/lib/gmail/types"
import type { Conversation } from "@/lib/mail/conversations"
import type { SavedView } from "@/lib/validations/views"

export type ComposeRequest = {
  to?: Address[]
  subject?: string
  text?: string
  forward?: Message
  draft?: { id: string; message: Message }
}

export type ConfirmRequest = { title: string; description: string; action: string; /** Rien ne sera perdu : bouton normal plutôt que rouge. */ safe?: boolean; onConfirm: () => void }

export type SettingsTab = "general" | "signature" | "vacation" | "filters" | "labels" | "account"
export type SettingsRequest = { tab: SettingsTab; filterFrom?: string }

export type MailContextValue = {
  me: Me
  /** Toutes mes adresses, alias compris. */
  mine: Set<string>
  labels: Label[]
  actions: MailActions
  /** Le dossier dont on montre les messages. Dans une vue enregistrée, celui où elle cherche. */
  view: string
  /** Ce qui est choisi dans la colonne : un dossier, un libellé ou une vue. */
  place: string
  /** Va à un dossier, un libellé ou une vue. */
  setView: (place: string) => void
  views: SavedView[]
  /** La vue enregistrée ouverte, s'il y en a une. */
  saved?: SavedView
  saveView: (view: Omit<SavedView, "id"> & { id?: string }) => SavedView
  /** Rend de quoi revenir en arrière. */
  removeView: (id: string) => () => void
  /** Ouvre la fenêtre pour créer ou modifier une vue. */
  openView: (draft?: Partial<SavedView>) => void
  search: string
  openKey: string | null
  /** `quiet` : au clavier, on parcourt. Le champ de réponse ne prend pas le focus, les raccourcis restent actifs. */
  open: (key: string, quiet?: boolean) => void
  /** Faut-il écrire tout de suite dans la discussion qui s'ouvre ? */
  quiet: RefObject<boolean>
  /** Le brouillon Gmail qui attend dans cette discussion. */
  draftOf: (key: string, threads?: ThreadSummary[]) => DraftSummary | undefined
  openShortcuts: () => void
  close: () => void
  compose: (request?: ComposeRequest) => void
  openLabels: (threads: ThreadSummary[]) => void
  /** Les sujets d'une discussion qui sont dans le dossier affiché : trier ici ne touche pas au reste. */
  scope: (conversation: Conversation) => ThreadSummary[]
  openSettings: (request?: SettingsRequest) => void
  openMenu: () => void
  confirm: (request: ConfirmRequest) => void
  /** Archive puis passe à la suite, comme on trie une pile de courrier. */
  dismiss: (conversation: Conversation, how: "archive" | "trash" | "spam") => void
  isMobile: boolean
}

export const MailContext = createContext<MailContextValue | null>(null)

export function useMail() {
  const value = use(MailContext)
  if (!value) throw new Error("useMail doit être utilisé dans MailApp")
  return value
}
