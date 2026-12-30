import type { NextConfig } from "next"

/** Sans clé Google, `/app` n'est qu'une démo de l'ancienne version web : en ligne, elle renvoie à l'accueil. `pnpm dev` l'ouvre toujours. */
const oldWebApp = process.env.NODE_ENV === "production" && !process.env.GOOGLE_CLIENT_ID?.trim()

const nextConfig: NextConfig = {
  devIndicators: false,
  // Seulement dans `Dockerfile` : une copie réduite du site, avec les seuls fichiers dont elle a besoin.
  output: process.env.SITE_IMAGE ? "standalone" : undefined,
  serverExternalPackages: ["nodemailer"],
  // Redirections temporaires : ces deux adresses peuvent revenir. Un seul prix, donc pas de page à part.
  redirects: async () => [
    { source: "/tarifs", destination: "/#prix", permanent: false },
    ...(oldWebApp ? [{ source: "/app/:path*", destination: "/", permanent: false }] : []),
  ],
  experimental: { optimizePackageImports: ["lucide-react", "date-fns"] },
}

export default nextConfig
