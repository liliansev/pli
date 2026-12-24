/** À l'ouverture, la fenêtre prend le focus plutôt que son premier bouton : rien ne paraît choisi d'avance. */
export const focusWindow = (e: Event) => {
  e.preventDefault()
  if (e.currentTarget instanceof HTMLElement) e.currentTarget.focus()
}
