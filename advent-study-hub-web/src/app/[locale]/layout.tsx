import type { Metadata } from 'next'
import type { ReactNode } from 'react'
import { Poppins } from 'next/font/google'
import { notFound } from 'next/navigation'
import '../globals.css'
import { Footer } from '@/components/Footer'
import { Header } from '@/components/Header'
import { getMessages, isLocale, locales, type Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'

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
    path: `/${params.locale}`
  })
}

export default async function LocaleLayout({ children, params }: LocaleLayoutProps) {
  if (!isLocale(params.locale)) {
    notFound()
  }

  const locale = params.locale as Locale
  const messages = await getMessages(locale)

  return (
    <html lang={locale} className={poppins.variable}>
      <body className="font-sans antialiased">
        <Header locale={locale} messages={{ nav: messages.nav }} />
        <main>{children}</main>
        <Footer locale={locale} />
      </body>
    </html>
  )
}
