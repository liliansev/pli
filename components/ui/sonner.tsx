"use client"

import { useTheme } from "next-themes"
import { Toaster as Sonner, type ToasterProps } from "sonner"
import { CircleCheckIcon, InfoIcon, TriangleAlertIcon, OctagonXIcon, Loader2Icon } from "lucide-react"
import { useIsMobile } from "@/hooks/use-media"

/**
 * Au téléphone, sous l'en-tête : ses boutons restent libres, et le bas appartient au pouce et au clavier. Sur ordinateur, au pied de la liste,
 * pour ne jamais couvrir ni la discussion ni le champ où l'on écrit.
 */
const Toaster = ({ ...props }: ToasterProps) => {
  const { theme = "system" } = useTheme()
  const mobile = useIsMobile()

  return (
    <Sonner
      theme={theme as ToasterProps["theme"]}
      position={mobile ? "top-center" : "bottom-left"}
      offset={{ left: "calc(var(--rail, 0rem) + 1rem)", bottom: "3.75rem", top: "calc(env(safe-area-inset-top) + 4.25rem)" }}
      mobileOffset={{ top: "calc(env(safe-area-inset-top) + 4.25rem)", left: "0.75rem", right: "0.75rem" }}
      className="toaster group"
      icons={{
        success: <CircleCheckIcon className="size-4" />,
        info: <InfoIcon className="size-4" />,
        warning: <TriangleAlertIcon className="size-4 text-sidebar-primary" />,
        error: <OctagonXIcon className="size-4 text-sidebar-primary" />,
        loading: <Loader2Icon className="size-4 animate-spin" />,
      }}
      style={
        {
          "--normal-bg": "var(--sidebar)",
          "--normal-text": "var(--sidebar-accent-foreground)",
          "--normal-border": "var(--sidebar-border)",
          "--border-radius": "0.875rem",
          "--width": "19rem",
        } as React.CSSProperties
      }
      toastOptions={{
        classNames: {
          toast: "min-h-13 gap-2.5! py-1! pr-1.5! pl-4! font-sans! shadow-lg!",
          title: "text-sm! font-medium! text-pretty",
          actionButton: "h-10! shrink-0 rounded-xl! bg-transparent! px-3! text-sm! font-bold! text-sidebar-primary! hover:bg-sidebar-accent! pointer-coarse:h-11!",
        },
      }}
      {...props}
    />
  )
}

export { Toaster }
