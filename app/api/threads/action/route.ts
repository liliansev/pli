import { pool } from "@/lib/gmail/client"
import { gmailRoute } from "@/lib/gmail/route"
import { threadActionSchema } from "@/lib/validations/mail"

export const POST = gmailRoute(async (gmail, request) => {
  const { ids, action, target } = threadActionSchema.parse(await request.json())
  await pool(ids, 8, (id) =>
    action === "delete"
      ? gmail.request(`/${target}/${id}`, { method: "DELETE" })
      : gmail.request(`/${target}/${id}/${action}`, { method: "POST" }),
  )
})
