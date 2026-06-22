import type { Metadata } from 'next'
import Image from 'next/image'
import { Bell, BookOpen, Download, Home, Library, PenLine, UserRound } from 'lucide-react'
import { FeatureCard } from '@/components/FeatureCard'
import { HeroSlider } from '@/components/HeroSlider'
import { ScriptureQuote } from '@/components/ScriptureQuote'
import { SectionWrapper } from '@/components/SectionWrapper'
import { AppStoreBadge } from '@/components/AppStoreBadge'
import { features } from '@/content/features'
import { getMessages, type Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'
import { playStoreUrl } from '@/lib/site'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent } from '@/components/ui/card'

type HomePageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: HomePageProps): Metadata {
  return pageMetadata({
    title: 'Advent Study Hub',
    description: 'Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, mission stories, notes, and offline downloads for Android.',
    path: `/${params.locale}`
  })
}

export default async function HomePage({ params }: HomePageProps) {
  const messages = await getMessages(params.locale)
  const appTabs = [
    {
      title: 'Home',
      description: 'Start with today’s verse, your current lesson, reading progress, and reminders.',
      icon: Home
    },
    {
      title: 'Study',
      description: 'Read Sabbath School lessons and open children, youth, and archived study materials.',
      icon: BookOpen
    },
    {
      title: 'Library',
      description: 'Find the Bible, EGW books, devotionals, hymns, mission stories, and saved highlights.',
      icon: Library
    },
    {
      title: 'Downloads',
      description: 'Open saved EGW books and devotionals when you want to read offline.',
      icon: Download
    },
    {
      title: 'Profile',
      description: 'Sign in when you want your highlights, notes, and study progress to sync.',
      icon: UserRound
    }
  ]

  return (
    <>
      <HeroSlider
        kicker="Advent Study Hub · Android"
        title={messages.home.heroTitle}
        body={messages.home.heroSubtitle}
        primaryHref={playStoreUrl}
        primaryLabel={messages.home.cta}
        secondaryHref={`/${params.locale}/features`}
        secondaryLabel="Explore features"
      />

      <SectionWrapper>
        <div className="mx-auto max-w-3xl text-center">
          <h2 className="font-display text-4xl font-bold text-ink">Study, read, sing, and save your progress in one app.</h2>
          <p className="mt-4 text-lg leading-8 text-muted">
            Advent Study Hub keeps your lesson, Bible, devotional reading, hymns, and saved study work close together.
          </p>
        </div>
        <div className="mt-12 grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          {features.map((feature) => (
            <FeatureCard key={feature.slug} locale={params.locale} {...feature} />
          ))}
        </div>
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <div className="mx-auto max-w-3xl text-center">
          <h2 className="font-display text-4xl font-bold text-ink">Move through the app without losing your place.</h2>
          <p className="mt-4 text-lg leading-8 text-muted">
            The main tabs make it clear where to start, where to read, where to save resources, and where to manage your study data.
          </p>
        </div>
        <div className="mt-12 grid gap-4 md:grid-cols-2 lg:grid-cols-5">
          {appTabs.map((tab) => {
            const Icon = tab.icon
            return (
              <Card key={tab.title} className="bg-white/95">
                <CardContent>
                  <div className="flex h-11 w-11 items-center justify-center rounded-md bg-navy text-white">
                    <Icon className="h-5 w-5" aria-hidden />
                  </div>
                  <h3 className="mt-5 text-xl font-extrabold text-ink">{tab.title}</h3>
                  <p className="mt-3 text-sm leading-6 text-muted">{tab.description}</p>
                </CardContent>
              </Card>
            )
          })}
        </div>
      </SectionWrapper>

      <SectionWrapper>
        <div className="grid gap-10 lg:grid-cols-[0.92fr_1.08fr] lg:items-center">
          <div>
            <Badge variant="outline">Library in the app</Badge>
            <h2 className="mt-5 font-display text-4xl font-bold text-ink">Lessons, books, songs, stories, and your saved study work.</h2>
            <p className="mt-4 text-lg leading-8 text-muted">
              Open EGW Books, the Bible, Lessons Archive, Devotionals, Hymns, Kids & Youth, Mission Stories, and Highlights from the Library tab.
            </p>
            <div className="mt-6 grid gap-3 text-sm font-semibold text-ink sm:grid-cols-2">
              <div className="flex items-center gap-3">
                <PenLine className="h-5 w-5 text-crimson" aria-hidden />
                Notes and highlights
              </div>
              <div className="flex items-center gap-3">
                <Bell className="h-5 w-5 text-crimson" aria-hidden />
                Daily study reminders
              </div>
            </div>
          </div>
          <div className="grid grid-cols-2 gap-3 sm:gap-4">
            {[
              ['/images/bible.png', 'Bible reader'],
              ['/images/egw.png', 'EGW library'],
              ['/images/hymns.png', 'Hymnal'],
              ['/images/kids-youth.png', 'Kids and youth']
            ].map(([src, label]) => (
              <div key={src} className="overflow-hidden rounded-md border border-slate-200 bg-white shadow-card">
                <div className="relative h-36 sm:h-44">
                  <Image src={src} alt="" fill sizes="(min-width: 1024px) 260px, 50vw" className="object-cover" />
                </div>
                <p className="p-3 text-sm font-bold text-ink">{label}</p>
              </div>
            ))}
          </div>
        </div>
      </SectionWrapper>

      <SectionWrapper>
        <ScriptureQuote quote="Study to show thyself approved unto God." cite="2 Timothy 2:15" />
      </SectionWrapper>

      <SectionWrapper tone="navy">
        <div className="grid gap-8 lg:grid-cols-[1fr_auto] lg:items-center">
          <div>
            <h2 className="font-display text-4xl font-bold">Start studying on Android.</h2>
            <p className="mt-4 max-w-2xl text-lg leading-8 text-white/75">
              Install the app, open the current lesson, and use the core study features without creating an account first.
            </p>
          </div>
          <AppStoreBadge label="Download Free on Google Play" />
        </div>
      </SectionWrapper>
    </>
  )
}
