import type { MetadataRoute } from "next"
import { siteUrl } from "@/lib/env"

const PAGES = ["/", "/confidentialite", "/conditions"]

export default function sitemap(): MetadataRoute.Sitemap {
  return PAGES.map((path) => ({ url: new URL(path, siteUrl).href }))
}
