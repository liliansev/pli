import { differenceInCalendarDays, format, isSameYear } from "date-fns"
import { fr } from "date-fns/locale"

export const timeOf = (ms: number) => format(ms, "HH:mm")

export function listDate(ms: number) {
  const days = differenceInCalendarDays(Date.now(), ms)
  if (days <= 0) return timeOf(ms)
  if (days === 1) return "Hier"
  if (days < 7) return format(ms, "EEEE", { locale: fr })
  return format(ms, isSameYear(ms, Date.now()) ? "d MMM" : "dd/MM/yyyy", { locale: fr })
}

export function dayLabel(ms: number) {
  const days = differenceInCalendarDays(Date.now(), ms)
  if (days <= 0) return "Aujourd'hui"
  if (days === 1) return "Hier"
  return format(ms, isSameYear(ms, Date.now()) ? "EEEE d MMMM" : "d MMMM yyyy", { locale: fr })
}

export const fullDate = (ms: number) => format(ms, "EEEE d MMMM yyyy 'à' HH:mm", { locale: fr })
