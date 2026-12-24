import { pool } from "@/lib/gmail/client"
import { gmailRoute } from "@/lib/gmail/route"
import { modifySchema } from "@/lib/validations/mail"

export const POST = gmailRoute(async (gmail, request) => {
  const { threadIds, messageIds, add, remove } = modifySchema.parse(await request.json())
  const body = { addLabelIds: add, removeLabelIds: remove }
  await Promise.all([
    pool(threadIds, 8, (id) => gmail.request(`/threads/${id}/modify`, { method: "POST", body })),
    messageIds.length > 0 &&
      gmail.request("/messages/batchModify", { method: "POST", body: { ids: messageIds, ...body } }),
  ])
})
