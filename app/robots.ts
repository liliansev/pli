import type { MetadataRoute } from "next"
import { siteUrl } from "@/lib/env"

/** `/app$` et non `/app` : ce préfixe bloquerait aussi l'icône `/apple-icon`. */
export default function robots(): MetadataRoute.Robots {
  return {
    rules: { userAgent: "*", allow: "/", disallow: ["/app$", "/app/", "/app?", "/api/"] },
    sitemap: new URL("/sitemap.xml", siteUrl).href,
  }
}
