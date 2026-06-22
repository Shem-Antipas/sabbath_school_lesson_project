export const locales = ['en', 'sw', 'luo', 'guz', 'ki'] as const
export type Locale = (typeof locales)[number]

export const defaultLocale: Locale = 'en'

export const languageNames: Record<Locale, { native: string; english: string }> = {
  en: { native: 'English', english: 'English' },
  sw: { native: 'Kiswahili', english: 'Swahili' },
  luo: { native: 'Dholuo', english: 'Dholuo' },
  guz: { native: 'Ekegusii', english: 'Ekegusii' },
  ki: { native: 'Gikuyu', english: 'Gikuyu' }
}

export function isLocale(value: string): value is Locale {
  return locales.includes(value as Locale)
}

export async function getMessages(locale: Locale) {
  switch (locale) {
    case 'sw':
      return (await import('../../messages/sw.json')).default
    case 'luo':
      return (await import('../../messages/luo.json')).default
    case 'guz':
      return (await import('../../messages/guz.json')).default
    case 'ki':
      return (await import('../../messages/ki.json')).default
    case 'en':
    default:
      return (await import('../../messages/en.json')).default
  }
}
