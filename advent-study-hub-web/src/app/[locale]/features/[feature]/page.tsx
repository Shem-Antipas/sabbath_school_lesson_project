import type { Metadata } from 'next'
import { notFound } from 'next/navigation'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { features, getFeature } from '@/content/features'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'
import { Card, CardContent } from '@/components/ui/card'

type FeaturePageProps = {
  params: { locale: Locale; feature: string }
}

export function generateStaticParams() {
  return features.flatMap((feature) => [{ feature: feature.slug }])
}

export function generateMetadata({ params }: FeaturePageProps): Metadata {
  const feature = getFeature(params.feature)

  if (!feature) {
    return {}
  }

  return pageMetadata({
    title: feature.title,
    description: `${feature.summary} Learn how this Advent Study Hub feature works in the Android app.`,
    path: `/${params.locale}/features/${feature.slug}`,
    image: feature.image
  })
}

export default function FeaturePage({ params }: FeaturePageProps) {
  const feature = getFeature(params.feature)

  if (!feature) {
    notFound()
  }

  const heroSlides = [
    { src: feature.image, alt: `${feature.title} preview.`, position: 'object-center' },
    { src: '/images/hero-app-library.png', alt: 'Advent Study Hub library screen shown on a phone.', position: 'object-[64%_center]' }
  ]

  return (
    <>
      <HeroSlider
        kicker="Feature"
        title={feature.title}
        body={feature.summary}
        primaryHref={`/${params.locale}/download`}
        primaryLabel="Download the app"
        slides={heroSlides}
      />

      <SectionWrapper>
        <div className="grid gap-10 lg:grid-cols-[0.9fr_1.1fr]">
          <div>
            <h2 className="font-display text-4xl font-bold text-ink">What it includes</h2>
            <p className="mt-4 text-lg leading-8 text-muted">{feature.summary}</p>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            {feature.bullets.map((item) => (
              <Card key={item}>
                <CardContent>
                  <p className="font-bold text-ink">{item}</p>
                </CardContent>
              </Card>
            ))}
          </div>
        </div>
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <div className="mx-auto max-w-3xl">
          <h2 className="font-display text-4xl font-bold text-ink">Questions about {feature.title}</h2>
          <div className="mt-8 space-y-4">
            {feature.faq.map(([question, answer]) => (
              <div key={question} className="rounded-md border border-slate-200 bg-white p-5">
                <h3 className="font-bold text-ink">{question}</h3>
                <p className="mt-2 leading-7 text-muted">{answer}</p>
              </div>
            ))}
          </div>
        </div>
      </SectionWrapper>
    </>
  )
}
