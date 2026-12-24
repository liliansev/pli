import "server-only"
import { format } from "date-fns"
import { fr } from "date-fns/locale"
import MailComposer from "nodemailer/lib/mail-composer"
import type { Gmail, GmailInit } from "@/lib/gmail/client"
import { toMessage } from "@/lib/gmail/parse"
import type { Message, RawMessage, SendAs } from "@/lib/gmail/types"
import { chatToHtml, displayName, escapeHtml, formatAddress, stripSubjectPrefix } from "@/lib/mail/format"
import type { OutgoingParsed } from "@/lib/validations/mail"
import { header } from "@/lib/gmail/parse"

type File = { filename: string; content: Buffer; contentType: string; cid?: string }

const bodyHtml = (message: Message) =>
  message.html.replace(/^[\s\S]*<body[^>]*>|<\/body>[\s\S]*$/gi, "") || escapeHtml(message.text).replace(/\n/g, "<br>")

const longDate = (ms: number) => format(ms, "EEE d MMM yyyy 'à' HH:mm", { locale: fr })

async function loadMessage(gmail: Gmail, id: string) {
  const raw = await gmail.request<RawMessage>(`/messages/${id}`, { query: { format: "full" } })
  return { raw, message: toMessage(raw) }
}

async function loadAttachments(gmail: Gmail, message: Message): Promise<File[]> {
  return Promise.all(
    message.attachments.map(async (file) => {
      const { data } = await gmail.request<{ data: string }>(`/messages/${message.id}/attachments/${file.id}`)
      return { filename: file.name, content: Buffer.from(data, "base64url"), contentType: file.mime, cid: file.cid }
    }),
  )
}

/** Construit le message MIME (RFC 822) à partir de la saisie. */
export async function buildMime(gmail: Gmail, input: OutgoingParsed, files: File[]): Promise<NonNullable<GmailInit["mime"]>> {
  const [origin, forward, { sendAs }] = await Promise.all([
    input.replyToId ? loadMessage(gmail, input.replyToId) : undefined,
    input.forwardId ? loadMessage(gmail, input.forwardId) : undefined,
    gmail.request<{ sendAs: SendAs[] }>("/settings/sendAs"),
  ])
  const sender = sendAs.find((s) => s.isDefault) ?? sendAs[0]
  const attachments = [...files]

  let subject = input.subject.trim()
  if (!subject && origin) {
    const base = stripSubjectPrefix(origin.message.subject)
    subject = base ? `Re: ${base}` : ""
  }

  if (input.reaction) {
    const name = sender?.displayName || gmail.name
    const line = `${name} a réagi avec ${input.reaction}`
    const mail = new MailComposer({
      from: sender && formatAddress({ name, email: sender.sendAsEmail }),
      to: input.to.map(formatAddress),
      cc: input.cc.map(formatAddress),
      subject,
      ...threadHeaders(origin),
      text: line,
      // Ordre recommandé par Google : texte, réaction, HTML.
      alternatives: [
        {
          contentType: "text/vnd.google.email-reaction+json; charset=utf-8",
          content: JSON.stringify({ version: 1, emoji: input.reaction }),
        },
        { contentType: "text/html; charset=utf-8", content: `<p>${escapeHtml(line)}</p>` },
      ],
    })
    return pack(await mail.compile().build(), origin?.raw.threadId)
  }

  let text = input.text
  let html = `<div dir="auto">${chatToHtml(input.text)}</div>`

  if (input.signature && sender?.signature) {
    html += `<br><div class="gmail_signature">${sender.signature}</div>`
    text += `\n\n-- \n${sender.signature.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "")}`
  }

  if (origin && input.quote) {
    const line = `Le ${longDate(origin.message.date)}, ${displayName(origin.message.from)} <${origin.message.from.email}> a écrit :`
    html += `<br><div class="gmail_quote"><div dir="ltr" class="gmail_attr">${escapeHtml(line)}<br></div><blockquote class="gmail_quote" style="margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex">${bodyHtml(origin.message)}</blockquote></div>`
    text += `\n\n${line}\n${origin.message.text.split("\n").map((l) => `> ${l}`).join("\n")}`
  }

  if (forward) {
    const { message } = forward
    const lines = [
      "---------- Message transféré ----------",
      `De : ${displayName(message.from)} <${message.from.email}>`,
      `Date : ${longDate(message.date)}`,
      `Objet : ${message.subject}`,
      `À : ${message.to.map((a) => a.email).join(", ")}`,
    ]
    html += `<br><div class="gmail_quote"><div dir="ltr" class="gmail_attr">${lines.map(escapeHtml).join("<br>")}<br><br></div>${bodyHtml(message)}</div>`
    text += `\n\n${lines.join("\n")}\n\n${message.text}`
    attachments.push(...(await loadAttachments(gmail, message)))
  }

  const mail = new MailComposer({
    from: sender && formatAddress({ name: sender.displayName ?? "", email: sender.sendAsEmail }),
    to: input.to.map(formatAddress),
    cc: input.cc.map(formatAddress),
    bcc: input.bcc.map(formatAddress),
    subject,
    ...threadHeaders(origin),
    text,
    html,
    attachments,
  })
  const node = mail.compile()
  // Sans cela, nodemailer retire la copie cachée et Gmail ne l'enverrait jamais.
  node.keepBcc = true
  return pack(await node.build(), origin?.raw.threadId)
}

function threadHeaders(origin?: { raw: RawMessage; message: Message }) {
  if (!origin?.message.rfcId) return {}
  const references = [header(origin.raw.payload, "References"), origin.message.rfcId].join(" ").trim()
  return { inReplyTo: origin.message.rfcId, references }
}

const pack = (raw: Buffer, threadId?: string) => ({ raw, threadId, wrap: (message: object): unknown => message })
