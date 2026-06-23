export const siteUrl = process.env.NEXT_PUBLIC_SITE_URL ?? 'https://advent-study-hub-web.vercel.app'
export const playStoreUrl =
  process.env.NEXT_PUBLIC_PLAY_STORE_URL ??
  'https://play.google.com/store/apps/details?id=adventist.study.hub'

export const appPackageName = 'adventist.study.hub'
export const appVersion = '2.0.3+13'
export const supportEmail = 'antipasshem@gmail.com'
export const monthlyDonationUrl =
  process.env.NEXT_PUBLIC_MONTHLY_DONATION_URL ?? 'https://paystack.shop/pay/goz18ltf0i'
export const oneTimeDonationUrl =
  process.env.NEXT_PUBLIC_ONE_TIME_DONATION_URL ?? 'https://paystack.shop/pay/adventstudyhub'

export function absoluteUrl(path = '') {
  return `${siteUrl}${path.startsWith('/') ? path : `/${path}`}`
}
