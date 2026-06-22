import type { Metadata } from 'next'
import Image from 'next/image'
import Link from 'next/link'
import { ArrowRight } from 'lucide-react'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { features } from '@/content/features'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent } from '@/components/ui/card'

type FeaturesPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: FeaturesPageProps): Metadata {
  return pageMetadata({
    title: 'Features',
    description: 'Explore Advent Study Hub features for lessons, Bible reading, EGW books, devotionals, hymns, children and youth resources, mission stories, downloads, highlights, and notes.',
    path: `/${params.locale}/features`
  })
}

export default function FeaturesPage({ params }: FeaturesPageProps) {
  return (
    <>
      <HeroSlider
        compact
        kicker="Features"
        title="Everything you need for daily study in the Android app."
        body="Read lessons, open Scripture, use devotionals and hymns, browse EGW and mission resources, save notes, and return to downloaded books offline."
      />

      {features.map((feature, index) => (
        <SectionWrapper key={feature.slug} tone={index % 2 === 0 ? 'white' : 'cream'}>
          <div className={`grid gap-10 lg:grid-cols-2 lg:items-center ${index % 2 === 1 ? 'lg:[&>*:first-child]:order-2' : ''}`}>
            <div>
              <span
                className="flex h-12 w-12 items-center justify-center rounded-md text-white"
                style={{ backgroundColor: feature.accent }}
              >
                {(() => {
                  const Icon = feature.icon
                  return <Icon className="h-6 w-6" aria-hidden />
                })()}
              </span>
              <h2 className="mt-5 font-display text-4xl font-bold text-ink">{feature.title}</h2>
              <p className="mt-4 text-lg leading-8 text-muted">{feature.description}</p>
              <ul className="mt-6 grid gap-3 text-sm text-ink">
                {feature.bullets.map((item) => (
                  <li key={item} className="rounded-md border border-slate-200 bg-white px-4 py-3 font-semibold shadow-sm">
                    {item}
                  </li>
                ))}
              </ul>
              <Link
                href={`/${params.locale}/features/${feature.slug}`}
                className="mt-6 inline-flex items-center gap-2 text-sm font-bold text-crimson"
              >
                Learn more <ArrowRight className="h-4 w-4" aria-hidden />
              </Link>
            </div>
            <Card className="overflow-hidden">
              <div className="relative h-72">
                <Image
                  src={feature.image}
                  alt=""
                  fill
                  sizes="(min-width: 1024px) 50vw, 100vw"
                  className="object-cover"
                />
                <div className="absolute inset-0 bg-gradient-to-t from-ink/78 via-ink/10 to-transparent" />
                <div className="absolute bottom-5 left-5 right-5">
                  <Badge className="bg-white text-ink">Inside the app</Badge>
                  <h3 className="mt-3 text-2xl font-bold text-white">{feature.title}</h3>
                </div>
              </div>
              <CardContent className="grid gap-3 sm:grid-cols-2">
                {feature.bullets.slice(0, 4).map((item) => (
                  <div key={item} className="rounded-md bg-cream p-3 text-sm font-semibold text-ink">
                    {item}
                  </div>
                ))}
              </CardContent>
            </Card>
          </div>
        </SectionWrapper>
      ))}
    </>
  )
}
