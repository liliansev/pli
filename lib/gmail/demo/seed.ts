import type { LabelColor } from "@/lib/gmail/types"

/** Personnes, entreprises et échanges entièrement fictifs. */
export const ME = { name: "Camille Roche", email: "camille@atelier-roche.example" }

type Person = { name: string; email: string }
export type SeedFile = { name: string; mime: string; file?: string; pdf?: string; cid?: string }
export type SeedMessage = {
  from?: Person
  to?: Person[]
  cc?: Person[]
  /** Minutes avant maintenant. */
  ago: number
  text: string
  html?: string
  files?: SeedFile[]
  labels?: string[]
  headers?: Record<string, string>
  /** Index du message visé dans le fil. */
  reactionTo?: number
  emoji?: string
}
export type SeedThread = { subject: string; labels?: string[]; messages: SeedMessage[] }

const H = 60
const D = 24 * H

const lea: Person = { name: "Léa Marchand", email: "lea.marchand@courriel.example" }
const karim: Person = { name: "Karim Benali", email: "karim@studio-lumen.example" }
const ines: Person = { name: "Inès Fabre", email: "ines@studio-lumen.example" }
const tom: Person = { name: "Tom Ferrand", email: "tom@studio-lumen.example" }
const maman: Person = { name: "Hélène Roche", email: "helene.roche@courriel.example" }
const sofia: Person = { name: "Sofia Nunes", email: "sofia@maisonnunes.example" }
const hugo: Person = { name: "Hugo Delmas", email: "hugo.delmas@courriel.example" }
const compta: Person = { name: "Cabinet Verdier", email: "contact@cabinet-verdier.example" }

const gazette: Person = { name: "La Gazette du Dehors", email: "bonjour@gazette-dehors.example" }
const colis: Person = { name: "Relais Colis Express", email: "notifications@relais-express.example" }
const banque: Person = { name: "Banque Horizon", email: "ne-pas-repondre@banque-horizon.example" }
const rail: Person = { name: "Railia", email: "billets@railia.example" }
const forge: Person = { name: "Forge", email: "notifications@forge.example" }
const marche: Person = { name: "Le Panier d'à côté", email: "coucou@panier-dacote.example" }
const spam: Person = { name: "Service Gains", email: "gagnant@loterie-internationale.example" }

const list = (host: string) => ({
  "List-Id": `<liste.${host}>`,
  "List-Unsubscribe": `<https://${host}/desinscription>, <mailto:stop@${host}?subject=Stop>`,
})

const mail = (body: string, ground = "#eef1f4") =>
  `<!doctype html><html><body style="margin:0;background:${ground};font-family:Helvetica,Arial,sans-serif;color:#1c2430"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:24px 12px"><table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;width:100%;background:#fff">${body}</table></td></tr></table></body></html>`

/** Réponse écrite dans Outlook : l'historique suit, sans rien pour le signaler que son en-tête. */
const outlook = (lines: string[], ...history: { head: string; lines: string[] }[]) => {
  const write = (text: string[]) => text.map((line) => `<p class="MsoNormal"><span>${line || "&nbsp;"}</span></p>`).join("")
  return `<html><body><div class="WordSection1">${write(lines)}${history.map((h) => `<div style="border:none;border-top:solid #E1E1E1 1.0pt;padding:3.0pt 0cm 0cm 0cm"><p class="MsoNormal">${h.head}</p></div>${write(h.lines)}`).join("")}</div></body></html>`
}

export const LABELS: { id: string; name: string; color?: LabelColor }[] = [
  { id: "Label_1", name: "Clients", color: { backgroundColor: "#4a86e8", textColor: "#ffffff" } },
  { id: "Label_2", name: "Famille", color: { backgroundColor: "#f691b3", textColor: "#000000" } },
  { id: "Label_3", name: "Factures", color: { backgroundColor: "#16a766", textColor: "#ffffff" } },
  { id: "Label_4", name: "Voyages", color: { backgroundColor: "#ffad47", textColor: "#000000" } },
  { id: "Label_5", name: "À lire" },
]

export const THREADS: SeedThread[] = [
  {
    subject: "Week-end canoë",
    labels: ["INBOX"],
    messages: [
      { from: lea, to: [ME], ago: 2 * D + 5 * H, text: "Coucou Camille !\n\nOn part toujours le 14 ? J'ai trouvé un gîte au bord du lac, 6 couchages, 45 € la nuit par personne." },
      { from: ME, to: [lea], ago: 2 * D + 4 * H, text: "Oui oui, je suis dedans 🙌\nTu as le lien ?" },
      { from: lea, to: [ME], ago: 2 * D + 3 * H, text: "Voilà : https://gite-du-lac.example/reservation\n\nIl faut verser l'acompte avant vendredi, sinon il part." },
      { from: ME, to: [lea], ago: D + 6 * H, text: "Acompte versé ! Je prends la tente au cas où." },
      { reactionTo: 3, emoji: "❤️", from: lea, to: [ME], ago: D + 5 * H, text: "Léa Marchand a réagi avec ❤️" },
      {
        from: lea, to: [ME], ago: 26, labels: ["UNREAD"],
        text: "Regarde ce qui nous attend 😍\n\nPhoto prise par la proprio la semaine dernière.",
        files: [
          { name: "lac-matin.jpg", mime: "image/jpeg", file: "plage.jpg" },
          { name: "bivouac.jpg", mime: "image/jpeg", file: "montagne.jpg" },
        ],
      },
      { from: lea, to: [ME], ago: 24, labels: ["UNREAD"], text: "Par contre il va faire froid le matin, prends une doudoune !" },
    ],
  },
  {
    subject: "Refonte du site : retours V2",
    labels: ["INBOX", "Label_1", "IMPORTANT"],
    messages: [
      { from: karim, to: [ME], ago: 3 * D + 2 * H, text: "Bonjour Camille,\n\nMerci pour la V2, l'équipe est très contente. Trois retours :\n\n- le titre de la page d'accueil est un peu long\n- on préfère la version avec la grande photo\n- il manque le lien vers les offres d'emploi\n\nTu penses pouvoir intégrer ça pour jeudi ?\n\nKarim" },
      { from: ME, to: [karim], ago: 3 * D + H, text: "Bonjour Karim,\n\nParfait, c'est noté. Jeudi midi, ça te va ?" },
      { from: karim, to: [ME], ago: 2 * D + 20 * H, text: "Impeccable, jeudi midi." },
      { from: ME, to: [karim], ago: 5 * H, text: "Voilà la V3 avec les trois corrections. J'ai aussi raccourci le menu sur mobile.", files: [{ name: "accueil-v3.jpg", mime: "image/jpeg", file: "bureau.jpg" }] },
      { from: karim, to: [ME], ago: 95, labels: ["UNREAD"], text: "Top, c'est exactement ça. On peut mettre en ligne lundi.\n\nJe te laisse m'envoyer la facture du solde ?" },
    ],
  },
  {
    subject: "Facture 2026-041",
    labels: ["Label_1", "Label_3"],
    messages: [
      { from: ME, to: [karim], ago: 16 * D, text: "Bonjour Karim,\n\nVoici la facture de l'acompte. Règlement à 30 jours.", files: [{ name: "Facture-2026-041.pdf", mime: "application/pdf", pdf: "Facture 2026-041 - Acompte 1 800 EUR" }] },
      { from: karim, to: [ME], ago: 15 * D, text: "Bien reçue, transmise à la compta. Virement en fin de semaine." },
    ],
  },
  {
    subject: "Anniversaire de papa",
    labels: ["INBOX", "Label_2"],
    messages: [
      { from: maman, to: [ME], ago: D + 3 * H, text: "Ma chérie,\n\nPour les 65 ans de papa, je pensais à un repas à la maison samedi en huit. Ton frère apporte le vin. Tu peux t'occuper du dessert ?" },
      { from: ME, to: [maman], ago: D + 2 * H, text: "Avec plaisir ! Fraisier ou forêt-noire ?" },
      { from: maman, to: [ME], ago: 3 * H, labels: ["STARRED"], text: "Fraisier, il adore ça. Et surtout il ne sait rien, alors chut 🤫", files: [{ name: "fraises-du-jardin.jpg", mime: "image/jpeg", file: "table.jpg" }] },
      { reactionTo: 2, emoji: "🤫", from: ME, to: [maman], ago: 2 * H + 50, text: "Camille Roche a réagi avec 🤫" },
    ],
  },
  {
    subject: "Atelier de jeudi",
    labels: ["INBOX", "Label_1"],
    messages: [
      { from: ines, to: [ME, tom, karim], ago: D + 8 * H, text: "Hello tous,\n\nOn se retrouve jeudi à 14 h salle Prisme. J'ai prévu 2 h : une heure sur le parcours d'inscription, une heure sur le contenu." },
      { from: tom, to: [ines], cc: [ME, karim], ago: D + 7 * H, text: "OK pour moi. J'apporte les chiffres du dernier test utilisateur." },
      { from: ME, to: [ines], cc: [tom, karim], ago: D + 6 * H + 30, text: "Présente ! Je peux préparer deux pistes de maquettes pour qu'on réagisse dessus." },
      { from: karim, to: [ME], cc: [ines, tom], ago: 4 * H + 20, text: "Bonne idée les deux pistes. Je serai en retard de 10 minutes, commencez sans moi." },
      { from: ines, to: [ME, tom, karim], ago: 4 * H, labels: ["UNREAD"], text: "Noté. Je réserve la salle jusqu'à 17 h au cas où." },
    ],
  },
  {
    subject: "Devis identité visuelle",
    labels: ["INBOX", "Label_1"],
    messages: [
      { from: sofia, to: [ME], ago: 5 * H + 40, labels: ["UNREAD"], text: "Bonjour,\n\nJe lance une maison de céramique à Bordeaux et Hugo Delmas m'a donné votre contact. J'aurais besoin d'un logo, d'étiquettes et d'une petite boutique en ligne.\n\nQuel serait votre tarif pour un premier projet comme celui-là ? L'ouverture est prévue en mars.\n\nBelle journée,\nSofia Nunes" },
    ],
  },
  {
    subject: "Tu gardes Réglisse ?",
    labels: ["INBOX"],
    messages: [
      { from: hugo, to: [ME], ago: 3 * D, text: "Salut ! Je pars dix jours en février, tu pourrais garder Réglisse ? Promis, il ne mange plus les chaussures.", files: [{ name: "reglisse.jpg", mime: "image/jpeg", file: "chien.jpg" }] },
      { from: ME, to: [hugo], ago: 2 * D + 22 * H, text: "Comment refuser avec une tête pareille" },
      { from: hugo, to: [ME], ago: 2 * D + 21 * H, text: "🐶" },
      { from: ME, to: [hugo], ago: 2 * D + 20 * H, text: "Tu me l'amènes quel jour ?" },
    ],
  },
  {
    subject: "Déclaration de TVA",
    labels: ["INBOX", "Label_3"],
    messages: [
      { from: compta, to: [ME], ago: 4 * D, text: "Bonjour,\n\nIl nous manque les justificatifs d'achats du mois dernier pour finaliser votre déclaration. Pouvez-vous nous les transmettre avant le 18 ?\n\nCordialement,\nLe Cabinet Verdier" },
      { from: ME, to: [compta], ago: 3 * D + 20 * H, text: "Bonjour,\n\nLes voici. Bonne journée.", files: [{ name: "justificatifs.pdf", mime: "application/pdf", pdf: "Justificatifs d'achats" }] },
      {
        from: compta, to: [ME], ago: 3 * D + 18 * H,
        text: "Bonjour,\n\nBien reçu, merci. Votre déclaration sera prête mardi.\n\nCordialement,\nLe Cabinet Verdier",
        html: outlook(
          ["Bonjour,", "", "Bien reçu, merci. Votre déclaration sera prête mardi.", "", "Cordialement,", "Le Cabinet Verdier"],
          {
            head: "<b>De :</b> Camille Roche &lt;camille@atelier-roche.example&gt;<br><b>Envoyé :</b> lundi 09:12<br><b>À :</b> Cabinet Verdier<br><b>Objet :</b> Re: Déclaration de TVA",
            lines: ["Bonjour,", "", "Les voici. Bonne journée."],
          },
          {
            head: "<b>De :</b> Cabinet Verdier &lt;contact@cabinet-verdier.example&gt;<br><b>Envoyé :</b> vendredi 16:40<br><b>À :</b> Camille Roche<br><b>Objet :</b> Déclaration de TVA",
            lines: ["Bonjour,", "", "Il nous manque les justificatifs d'achats du mois dernier pour finaliser votre déclaration. Pouvez-vous nous les transmettre avant le 18 ?", "", "Cordialement,", "Le Cabinet Verdier"],
          },
          {
            head: "<b>De :</b> Tom Ferrand &lt;tom@studio-lumen.example&gt;<br><b>Envoyé :</b> jeudi 11:05<br><b>À :</b> Cabinet Verdier<br><b>Objet :</b> Déclaration de TVA",
            lines: ["Bonjour,", "", "Je vous confirme que Camille gère la TVA de l'atelier à partir de ce mois-ci."],
          },
        ),
      },
    ],
  },
  {
    subject: "Trois refuges ouverts tout l'hiver",
    labels: ["INBOX", "Label_5"],
    messages: [
      {
        from: gazette, to: [ME], ago: 7 * H, labels: ["UNREAD"], headers: list("gazette-dehors.example"),
        text: "Trois refuges ouverts tout l'hiver, et comment s'y rendre sans voiture.",
        files: [{ name: "couverture.jpg", mime: "image/jpeg", file: "montagne.jpg", cid: "couverture" }],
        html: mail(`<tr><td style="padding:28px 32px 16px;font-size:14px;color:#0f5a4c;font-weight:bold">La Gazette du Dehors</td></tr><tr><td><img src="cid:couverture" width="560" alt="Une tente dans la neige" style="display:block;width:100%"></td></tr><tr><td style="padding:28px 32px"><h1 style="margin:0 0 12px;font-size:28px;line-height:1.15">Trois refuges ouverts tout l'hiver</h1><p style="margin:0 0 16px;font-size:16px;line-height:1.6;color:#3b4654">Dormir en altitude en plein mois de janvier, sans raquettes de compétition ni voiture : on a testé trois itinéraires accessibles en train puis en navette.</p><p style="margin:0 0 24px;font-size:16px;line-height:1.6;color:#3b4654">Au programme : une soupe à l'oignon mémorable, un poêle capricieux et le plus beau lever de soleil de l'année.</p><a href="https://gazette-dehors.example/refuges" style="display:inline-block;background:#0f5a4c;color:#fff;padding:14px 22px;text-decoration:none;font-weight:bold">Lire le carnet de route</a></td></tr>`, "#dfe9e4"),
      },
    ],
  },
  {
    subject: "Une ville, deux jours, zéro musée",
    labels: ["Label_5"],
    messages: [
      {
        from: gazette, to: [ME], ago: 7 * D + 7 * H, headers: list("gazette-dehors.example"),
        text: "Une ville, deux jours, zéro musée.",
        files: [{ name: "ville.jpg", mime: "image/jpeg", file: "ville.jpg", cid: "ville" }],
        html: mail(`<tr><td style="padding:28px 32px 16px;font-size:14px;color:#0f5a4c;font-weight:bold">La Gazette du Dehors</td></tr><tr><td><img src="cid:ville" width="560" alt="Une ville au bord de l'eau" style="display:block;width:100%"></td></tr><tr><td style="padding:28px 32px"><h1 style="margin:0 0 12px;font-size:28px;line-height:1.15">Une ville, deux jours, zéro musée</h1><p style="margin:0;font-size:16px;line-height:1.6;color:#3b4654">Marcher sans plan, suivre les tramways, manger debout. Notre méthode pour un week-end sans liste à cocher.</p></td></tr>`, "#dfe9e4"),
      },
    ],
  },
  {
    subject: "Votre colis arrive demain",
    labels: ["INBOX"],
    messages: [
      {
        from: colis, to: [ME], ago: 9 * H, headers: { "Auto-Submitted": "auto-generated" }, text: "Votre colis arrive demain entre 9 h et 12 h.",
        html: mail(`<tr><td style="padding:28px 32px;background:#1d3fbb;color:#fff;font-size:18px;font-weight:bold">Relais Colis Express</td></tr><tr><td style="padding:28px 32px"><h1 style="margin:0 0 8px;font-size:24px">Votre colis arrive demain</h1><p style="margin:0 0 20px;font-size:16px;line-height:1.5;color:#3b4654">Entre 9 h et 12 h, au 12 rue des Tanneurs.</p><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="font-size:14px;border-top:1px solid #dde3ea"><tr><td style="padding:12px 0;color:#5a6675">Numéro de suivi</td><td align="right" style="padding:12px 0;font-weight:bold">RX 4471 0926</td></tr><tr><td style="padding:12px 0;color:#5a6675;border-top:1px solid #dde3ea">Expéditeur</td><td align="right" style="padding:12px 0;font-weight:bold;border-top:1px solid #dde3ea">Papeterie Lenoir</td></tr></table></td></tr>`),
      },
    ],
  },
  {
    subject: "Votre billet Paris – Annecy",
    labels: ["INBOX", "Label_4"],
    messages: [
      {
        from: rail, to: [ME], ago: D + 10 * H, headers: { "Auto-Submitted": "auto-generated" }, text: "Votre billet Paris – Annecy est prêt.", files: [{ name: "billet-paris-annecy.pdf", mime: "application/pdf", pdf: "Billet Paris - Annecy, voiture 6, place 41" }],
        html: mail(`<tr><td style="padding:28px 32px 0;font-size:18px;font-weight:bold;color:#7a1f3d">Railia</td></tr><tr><td style="padding:20px 32px 28px"><h1 style="margin:0 0 20px;font-size:24px">Bon voyage, Camille</h1><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td style="font-size:28px;font-weight:bold">07:42</td><td align="center" style="color:#5a6675;font-size:14px">3 h 48, direct</td><td align="right" style="font-size:28px;font-weight:bold">11:30</td></tr><tr><td style="font-size:14px;color:#5a6675">Paris</td><td></td><td align="right" style="font-size:14px;color:#5a6675">Annecy</td></tr></table><p style="margin:20px 0 0;font-size:15px;color:#3b4654">Voiture 6, place 41, côté fenêtre.</p></td></tr>`),
      },
    ],
  },
  {
    subject: "Votre relevé du mois est disponible",
    labels: ["INBOX", "Label_3"],
    messages: [{ from: banque, to: [ME], ago: 2 * D + 9 * H, headers: { "Auto-Submitted": "auto-generated" }, text: "Bonjour,\n\nVotre relevé de compte est disponible dans votre espace client.\n\nCeci est un message automatique, merci de ne pas y répondre." }],
  },
  {
    subject: "[atelier/site] Le formulaire de contact n'envoie plus rien (#218)",
    labels: ["INBOX"],
    messages: [
      { from: forge, to: [ME], ago: D + 4 * H, headers: list("forge.example"), text: "tferrand a ouvert un ticket :\n\nDepuis la mise à jour de ce matin, le bouton « Envoyer » tourne dans le vide sur Safari." },
      { from: forge, to: [ME], ago: 6 * H, labels: ["UNREAD"], headers: list("forge.example"), text: "tferrand a commenté :\n\nCorrigé dans la dernière version. Tu peux vérifier de ton côté ?" },
    ],
  },
  {
    subject: "Les paniers de la semaine",
    labels: ["INBOX"],
    messages: [{ from: marche, to: [ME], ago: 3 * D + 6 * H, headers: list("panier-dacote.example"), text: "Bonjour Camille,\n\nCette semaine : poireaux, betteraves, clémentines et une tomme de brebis. À retirer jeudi avant 19 h.\n\nÀ bientôt !" }],
  },
  {
    subject: "Crémaillère",
    labels: [],
    messages: [
      { from: lea, to: [ME], ago: 34 * D, text: "Merci d'être venue samedi, et merci pour la plante ! Elle a déjà un prénom : Josiane." },
      { from: ME, to: [lea], ago: 34 * D - 40, text: "Longue vie à Josiane 🌱" },
    ],
  },
  {
    subject: "Codes de la box",
    labels: ["Label_2", "STARRED"],
    messages: [{ from: maman, to: [ME], ago: 52 * D, labels: ["STARRED"], text: "Pour ne plus me les redemander : le code est sur l'étiquette sous la box, papa a mis une photo dans l'album." }],
  },
  {
    subject: "Vous avez été tiré au sort !!!",
    labels: ["SPAM"],
    messages: [{ from: spam, to: [ME], ago: 12 * H, labels: ["UNREAD"], text: "Félicitations, votre adresse a gagné 950 000 €. Répondez vite avec vos coordonnées bancaires." }],
  },
  {
    subject: "Soldes privées : dernier jour",
    labels: ["TRASH"],
    messages: [{ from: marche, to: [ME], ago: 6 * D, headers: list("panier-dacote.example"), text: "Dernier jour pour profiter de nos paniers découverte." }],
  },
]

export const DRAFTS: { to: Person[]; subject: string; text: string; ago: number }[] = [
  { to: [sofia], subject: "Re: Devis identité visuelle", text: "Bonjour Sofia,\n\nMerci pour votre message, votre projet me plaît beaucoup. Pour vous répondre précisément, j'aurais deux questions :", ago: 3 * H },
]

export const REPLIES = [
  "Bien reçu, merci !",
  "Parfait, on fait comme ça 👍",
  "Super. Je regarde et je te redis dans la journée.",
  "Merci pour ta réponse rapide !",
]
