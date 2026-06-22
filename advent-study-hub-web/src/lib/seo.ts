import type { Metadata } from 'next'
import { absoluteUrl, siteUrl } from './site'

type SeoInput = {
  title: string
  description: string
  path?: string
  image?: string
}

export function pageMetadata({ title, description, path = '/', image = '/images/app-icon.png' }: SeoInput): Metadata {
  const fullTitle = title.includes('Advent Study Hub') ? title : `${title} | Advent Study Hub`
  const url = absoluteUrl(path)
  const imageUrl = image.startsWith('http') ? image : absoluteUrl(image)

  return {
    metadataBase: new URL(siteUrl),
    title: fullTitle,
    description,
    alternates: { canonical: url },
    openGraph: {
      title: fullTitle,
      description,
      url,
      siteName: 'Advent Study Hub',
      images: [{ url: imageUrl, width: 1200, height: 630 }],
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
