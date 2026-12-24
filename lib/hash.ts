/** Nombre stable tiré d'un texte : même personne, même couleur et même doublure partout. */
export function hash(text: string) {
  let value = 2166136261
  for (let i = 0; i < text.length; i++) value = Math.imul(value ^ text.charCodeAt(i), 16777619)
  return value >>> 0
}
