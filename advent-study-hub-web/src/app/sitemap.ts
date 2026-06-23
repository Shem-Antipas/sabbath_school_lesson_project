import type { MetadataRoute } from 'next'
import { features } from '@/content/features'
import { posts } from '@/content/blog'
import { locales } from '@/lib/i18n'
import { absoluteUrl } from '@/lib/site'

export default function sitemap(): MetadataRoute.Sitemap {
  const staticRoutes = ['', '/features', '/about', '/blog', '/download', '/donate', '/faq', '/support', '/privacy-policy', '/terms']
  const entries: MetadataRoute.Sitemap = []

  for (const locale of locales) {
    for (const route of staticRoutes) {
      entries.push({ url: absoluteUrl(`/${locale}${route}`), changeFrequency: 'weekly', priority: route === '' ? 1 : 0.7 })
    }

    for (const feature of features) {
      entries.push({ url: absoluteUrl(`/${locale}/features/${feature.slug}`), changeFrequency: 'monthly', priority: 0.7 })
    }

    for (const post of posts) {
      entries.push({ url: absoluteUrl(`/${locale}/blog/${post.slug}`), changeFrequency: 'monthly', priority: 0.5 })
    }
  }

  return entries
}
