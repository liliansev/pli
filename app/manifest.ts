import type { MetadataRoute } from "next"
import { APP_PATH, SITE_DESCRIPTION, SITE_NAME } from "@/lib/site"

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: SITE_NAME,
    short_name: SITE_NAME,
    description: SITE_DESCRIPTION,
    lang: "fr",
    id: APP_PATH,
    start_url: APP_PATH,
    // « browser » : le navigateur ne propose pas d'installer la version web, en pause. « standalone » la rend de nouveau installable.
    display: "browser",
    background_color: "#fcfdff",
    theme_color: "#fcfdff",
    icons: [
      { src: "/icon.svg", sizes: "any", type: "image/svg+xml" },
      { src: "/apple-icon", sizes: "180x180", type: "image/png" },
    ],
  }
}
