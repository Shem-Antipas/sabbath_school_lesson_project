import type { Metadata } from 'next'
import Image from 'next/image'
import { BookOpen, Download, Home, Languages, Library, MessageCircle, Music2, PenLine, UserRound } from 'lucide-react'
import { HeroSlider } from '@/components/HeroSlider'
import { ScriptureQuote } from '@/components/ScriptureQuote'
import { SectionWrapper } from '@/components/SectionWrapper'
import { TrustStrip } from '@/components/TrustStrip'
import { AppStoreBadge } from '@/components/AppStoreBadge'
import { getMessages, type Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'
import { absoluteUrl, playStoreUrl } from '@/lib/site'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent } from '@/components/ui/card'

type HomePageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: HomePageProps): Metadata {
  return pageMetadata({
    title: 'Advent Study Hub',
    description: 'Sabbath School lessons, Bible reading, EGW books, devotionals, hymns, mission stories, notes, and offline downloads for Android.',
    path: `/${params.locale}`,
    image: seoImages.home
  })
}

export default async function HomePage({ params }: HomePageProps) {
  const messages = await getMessages(params.locale)
  const shareText = encodeURIComponent(
    `Soma masomo ya Sabato kwa Kiswahili na English. Download Advent Study Hub free: ${absoluteUrl(`/${params.locale}/download`)}`
  )
  const studyPaths = [
    {
      title: 'Study for Sabbath',
      description: 'Start with the current lesson, open Scripture, and keep mission stories nearby for class and family discussion.',
      items: ['Sabbath School lessons', 'Bible reader', 'Mission stories'],
      icon: BookOpen
    },
    {
      title: 'Keep your library close',
      description: 'Return to EGW books, devotionals, and hymns from one Library tab instead of jumping between apps.',
      items: ['EGW books', 'Daily devotionals', 'Hymnal'],
      icon: Library
    },
    {
      title: 'Come back where you stopped',
      description: 'Use notes, highlights, reminders, and saved resources to continue studying even when connection is limited.',
      items: ['Highlights and notes', 'Downloads', 'Study reminders'],
      icon: PenLine
    }
  ]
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
        kicker="Advent Study Hub"
        title={messages.home.heroTitle}
        body={messages.home.heroSubtitle}
        primaryHref={playStoreUrl}
        primaryLabel={messages.home.cta}
      />

      <SectionWrapper>
        <TrustStrip />
        <div className="mx-auto mb-10 grid max-w-5xl gap-4 rounded-md border border-crimson/20 bg-crimson/5 p-5 shadow-card dark:border-white/10 dark:bg-white/5 md:grid-cols-[auto_1fr] md:items-center">
          <div className="flex h-12 w-12 items-center justify-center rounded-md bg-crimson text-white">
            <Languages className="h-6 w-6" aria-hidden />
          </div>
          <div>
            <h2 className="text-2xl font-extrabold text-ink dark:text-white">Lessons in English and Kiswahili.</h2>
            <p className="mt-2 leading-7 text-muted dark:text-white/64">
              Switch lesson language when source content is available, with English and Kiswahili placed where East African Sabbath School members can find them quickly.
            </p>
          </div>
        </div>
        <div className="mx-auto max-w-3xl text-center">
          <h2 className="font-display text-4xl font-bold text-ink">A Sabbath study flow, not a feature list.</h2>
          <p className="mt-4 text-lg leading-8 text-muted">
            Move from lesson study to Scripture, books, hymns, and saved notes in the same rhythm you already use before and during Sabbath School.
          </p>
        </div>
        <div className="mt-12 grid gap-5 lg:grid-cols-3">
          {studyPaths.map((path) => {
            const Icon = path.icon
            return (
              <Card key={path.title} className="bg-white/95">
                <CardContent>
                  <div className="flex h-12 w-12 items-center justify-center rounded-md bg-navy text-white">
                    <Icon className="h-6 w-6" aria-hidden />
                  </div>
                  <h3 className="mt-5 text-2xl font-extrabold text-ink">{path.title}</h3>
                  <p className="mt-3 text-sm leading-6 text-muted">{path.description}</p>
                  <ul className="mt-5 space-y-2">
                    {path.items.map((item) => (
                      <li key={item} className="rounded-md border border-slate-200 bg-cream px-3 py-2 text-sm font-semibold text-ink">
                        {item}
                      </li>
                    ))}
                  </ul>
                </CardContent>
              </Card>
            )
          })}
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
            <h2 className="mt-5 font-display text-4xl font-bold text-ink">Find what you need before church starts.</h2>
            <p className="mt-4 text-lg leading-8 text-muted">
              The Library tab keeps books, songs, stories, and saved study work together so a Sabbath morning does not become a search through many apps.
            </p>
            <div className="mt-6 grid gap-3 text-sm font-semibold text-ink sm:grid-cols-2">
              <div className="flex items-center gap-3">
                <PenLine className="h-5 w-5 text-crimson" aria-hidden />
                Notes and highlights
              </div>
              <div className="flex items-center gap-3">
                <Music2 className="h-5 w-5 text-crimson" aria-hidden />
                Hymns and devotionals
              </div>
            </div>
          </div>
          <figure className="mx-auto w-full max-w-[17rem] sm:max-w-[19rem]">
            <div className="overflow-hidden rounded-[1.5rem] bg-white shadow-2xl ring-1 ring-slate-200 dark:bg-[#0f172a] dark:ring-white/10">
              <Image
                src="/images/homepage-faith-daily.jpeg"
                alt="Grow Your Faith Daily artwork showing the Advent Study Hub Sabbath School screen."
                width={739}
                height={1600}
                sizes="(max-width: 768px) 68vw, 19rem"
                className="h-auto w-full"
              />
            </div>
            <figcaption className="mt-4 text-center text-sm font-semibold leading-6 text-muted">
              Current lesson and Library views keep your Sabbath resources one tap away.
            </figcaption>
          </figure>
        </div>
      </SectionWrapper>

      <SectionWrapper>
        <ScriptureQuote quote="Study to show thyself approved unto God." cite="2 Timothy 2:15" />
      </SectionWrapper>

      <SectionWrapper tone="cream">
        <div className="grid gap-8 lg:grid-cols-[1fr_auto] lg:items-center">
          <div>
            <div className="flex items-center gap-3 text-crimson">
              <MessageCircle className="h-6 w-6" aria-hidden />
              <p className="text-sm font-extrabold uppercase tracking-[0.16em]">Share with your class</p>
            </div>
            <h2 className="mt-4 font-display text-4xl font-bold text-ink">Send it to your Sabbath School WhatsApp group.</h2>
            <p className="mt-4 max-w-2xl text-lg leading-8 text-muted">
              The share message highlights English and Kiswahili lesson access, then points friends straight to the download page.
            </p>
          </div>
          <a
            href={`https://wa.me/?text=${shareText}`}
            className="inline-flex min-h-12 items-center justify-center gap-2 rounded-md bg-[#128C7E] px-5 py-3 text-sm font-semibold text-white shadow-card transition hover:bg-[#0f7569]"
          >
            <MessageCircle className="h-4 w-4" aria-hidden />
            Share on WhatsApp
          </a>
        </div>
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
