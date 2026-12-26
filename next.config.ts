import type { NextConfig } from "next"

const nextConfig: NextConfig = {
  devIndicators: false,
  serverExternalPackages: ["nodemailer"],
  // Un seul prix, donc pas de page à part. Redirection temporaire : elle peut revenir.
  redirects: async () => [{ source: "/tarifs", destination: "/#prix", permanent: false }],
  experimental: { optimizePackageImports: ["lucide-react", "date-fns"] },
}

export default nextConfig
