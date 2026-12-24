import { z } from "zod"

const optional = z.string().trim().min(1).optional().or(z.literal("").transform(() => undefined))

const envSchema = z.object({
  GOOGLE_CLIENT_ID: optional,
  GOOGLE_CLIENT_SECRET: optional,
  BETTER_AUTH_SECRET: z.string().trim().min(32).optional().or(z.literal("").transform(() => undefined)),
  BETTER_AUTH_URL: z.url().optional().or(z.literal("").transform(() => undefined)),
})

export const env = envSchema.parse({
  GOOGLE_CLIENT_ID: process.env.GOOGLE_CLIENT_ID,
  GOOGLE_CLIENT_SECRET: process.env.GOOGLE_CLIENT_SECRET,
  BETTER_AUTH_SECRET: process.env.BETTER_AUTH_SECRET,
  BETTER_AUTH_URL: process.env.BETTER_AUTH_URL,
})

/** Sans ces trois clés, seule la démo est disponible. */
export const googleReady = Boolean(env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_SECRET && env.BETTER_AUTH_SECRET)

/** Adresse publique du site, pour les liens de partage, le plan du site et robots.txt. */
export const siteUrl = env.BETTER_AUTH_URL ?? "http://localhost:3000"
