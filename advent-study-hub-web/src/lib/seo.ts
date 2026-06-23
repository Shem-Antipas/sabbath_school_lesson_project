import type { Metadata } from 'next'
import { absoluteUrl, siteUrl } from './site'

type SeoInput = {
  title: string
  description: string
  path?: string
  image?: string
}

export const seoImages = {
  default: '/images/og-card.png',
  home: '/images/og-card.png',
  about: '/images/hero-app-home.png',
  blog: '/images/lesson.png',
  download: '/images/hero-app-library.png',
  donate: '/images/og-card.png',
  faq: '/images/hero-app-home.png',
  support: '/images/hero-app-library.png',
  legal: '/images/og-card.png',
  devotional: '/images/devotional-cover.png',
  lesson: '/images/lesson.png'
} as const

export function pageMetadata({ title, description, path = '/', image }: SeoInput): Metadata {
  const fullTitle = title.includes('Advent Study Hub') ? title : `${title} | Advent Study Hub`
  const url = absoluteUrl(path)
  const imagePath = image ?? seoImages.default
  const imageUrl = imagePath.startsWith('http') ? imagePath : absoluteUrl(imagePath)

  return {
    metadataBase: new URL(siteUrl),
    title: fullTitle,
    description,
    applicationName: 'Advent Study Hub',
    creator: 'Inkwell Creations',
    publisher: 'Inkwell Creations',
    alternates: { canonical: url },
    openGraph: {
      title: fullTitle,
      description,
      url,
      siteName: 'Advent Study Hub',
      images: [{ url: imageUrl, width: 1200, height: 630, alt: 'Advent Study Hub Android app preview' }],
      type: 'website'
    },
    twitter: {
      card: 'summary_large_image',
      title: fullTitle,
      description,
      images: [imageUrl]
    }
  }
}
