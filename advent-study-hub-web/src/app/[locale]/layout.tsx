import type { Metadata } from 'next'
import type { ReactNode } from 'react'
import { Playfair_Display, Poppins } from 'next/font/google'
import { notFound } from 'next/navigation'
import '../globals.css'
import { Footer } from '@/components/Footer'
import { Header } from '@/components/Header'
import { getMessages, isLocale, locales, type Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'
import { absoluteUrl, appPackageName, playStoreUrl } from '@/lib/site'

type LocaleLayoutProps = {
  children: ReactNode
  params: { locale: string }
}

type LocaleParams = {
  params: { locale: string }
}

const poppins = Poppins({
  subsets: ['latin'],
  weight: ['300', '400', '500', '600', '700', '800'],
  variable: '--font-poppins',
  display: 'swap'
})

const playfair = Playfair_Display({
  subsets: ['latin'],
  weight: ['600', '700'],
  variable: '--font-playfair',
  display: 'swap'
})

export function generateStaticParams() {
  return locales.map((locale) => ({ locale }))
}

export function generateMetadata({ params }: LocaleParams): Metadata {
  if (!isLocale(params.locale)) {
    return {}
  }

  return pageMetadata({
    title: 'Advent Study Hub',
    description: 'An Android app for Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, notes, and saved study resources.',
    path: `/${params.locale}`,
    image: seoImages.home
  })
}

export default async function LocaleLayout({ children, params }: LocaleLayoutProps) {
  if (!isLocale(params.locale)) {
    notFound()
  }

  const locale = params.locale as Locale
  const messages = await getMessages(locale)
  const softwareApplicationJsonLd = {
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: 'Advent Study Hub',
    applicationCategory: 'EducationalApplication',
    operatingSystem: 'Android',
    softwareVersion: 'Android app',
    url: absoluteUrl(`/${locale}`),
    downloadUrl: playStoreUrl,
    installUrl: playStoreUrl,
    image: absoluteUrl(seoImages.default),
    description:
      'An Android app for Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, notes, and saved study resources.',
    identifier: appPackageName,
    offers: {
      '@type': 'Offer',
      price: '0',
      priceCurrency: 'USD'
    },
    publisher: {
      '@type': 'Organization',
      name: 'Inkwell Creations'
    }
  }

  return (
    <html lang={locale} className={`${poppins.variable} ${playfair.variable}`}>
      <body className="font-sans antialiased">
        <script
          type="application/ld+json"
          dangerouslySetInnerHTML={{ __html: JSON.stringify(softwareApplicationJsonLd) }}
        />
        <Header locale={locale} messages={{ nav: messages.nav }} />
        <main>{children}</main>
        <Footer locale={locale} />
      </body>
    </html>
  )
}
