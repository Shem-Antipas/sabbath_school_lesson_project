import type { Metadata } from 'next'
import Link from 'next/link'
import { ArrowRight } from 'lucide-react'
import { DeviceMockup } from '@/components/DeviceMockup'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { features } from '@/content/features'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type FeaturesPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: FeaturesPageProps): Metadata {
  return pageMetadata({
    title: 'Features',
    description: 'Explore Advent Study Hub features for lessons, Bible reading, EGW books, devotionals, hymns, children and youth resources, mission stories, downloads, highlights, and notes.',
    path: `/${params.locale}/features`,
    image: seoImages.download
  })
}

export default function FeaturesPage({ params }: FeaturesPageProps) {
  return (
    <>
      <HeroSlider
        kicker="Features"
        title="Study tools in one app."
        body="Lessons, Bible, EGW, hymns, notes, and downloads."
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
            <DeviceMockup
              src={feature.image}
              alt={`${feature.title} preview inside the Advent Study Hub Android app.`}
              imageClassName="object-center"
              sizes="(max-width: 768px) 78vw, 22rem"
              caption={feature.summary}
            />
          </div>
        </SectionWrapper>
      ))}
    </>
  )
}
