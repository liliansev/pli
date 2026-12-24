"use client"

import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"

const KEYS: { title: string; keys: [string[], string][] }[] = [
  {
    title: "Se déplacer",
    keys: [
      [["↑", "↓"], "Discussion précédente, suivante"],
      [["/"], "Rechercher"],
      [["Échap"], "Quitter le champ, puis la discussion"],
      [["?"], "Afficher cette aide"],
    ],
  },
  {
    title: "Écrire",
    keys: [
      [["N"], "Nouveau message"],
      [["R"], "Répondre"],
      [["Maj", "Entrée"], "Aller à la ligne"],
    ],
  },
  {
    title: "Trier la discussion ouverte",
    keys: [
      [["E"], "Archiver"],
      [["L"], "Libellés"],
      [["U"], "Marquer comme non lue"],
      [["#", "Suppr"], "Mettre à la corbeille"],
    ],
  },
]

export function ShortcutsDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  return (
    <Dialog open={open} onOpenChange={(next) => !next && onClose()}>
      <DialogContent aria-describedby={undefined} className="max-h-[86dvh] gap-0 overflow-y-auto p-6 sm:max-w-md">
        <DialogTitle className="text-lg font-bold">Raccourcis clavier</DialogTitle>
        {KEYS.map(({ title, keys }) => (
          <section key={title} className="mt-5">
            <h3 className="text-sm text-muted-foreground">{title}</h3>
            <dl className="mt-1">
              {keys.map(([combination, action]) => (
                <div key={action} className="flex min-h-10 items-center justify-between gap-4">
                  <dt className="order-last flex shrink-0 gap-1">
                    {combination.map((key) => <kbd key={key} className="flex h-7 min-w-7 items-center justify-center rounded-lg bg-secondary px-2 font-sans text-xs font-semibold text-secondary-foreground">{key}</kbd>)}
                  </dt>
                  <dd className="text-sm">{action}</dd>
                </div>
              ))}
            </dl>
          </section>
        ))}
        <p className="mt-5 text-sm text-pretty text-muted-foreground">Quand tu es en train d&apos;écrire, appuie d&apos;abord sur Échap pour trier au clavier.</p>
      </DialogContent>
    </Dialog>
  )
}
