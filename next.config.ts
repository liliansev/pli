import type { NextConfig } from "next"

const nextConfig: NextConfig = {
  devIndicators: false,
  serverExternalPackages: ["nodemailer"],
  // Il n'y a plus d'offres à comparer. Redirection temporaire : la page peut revenir.
  redirects: async () => [{ source: "/tarifs", destination: "/", permanent: false }],
  experimental: { optimizePackageImports: ["lucide-react", "date-fns"] },
}

export default nextConfig
