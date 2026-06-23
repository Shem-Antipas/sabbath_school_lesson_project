import type { Metadata } from 'next'
import Link from 'next/link'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { posts } from '@/content/blog'
import type { Locale } from '@/lib/i18n'
import { pageMetadata, seoImages } from '@/lib/seo'

type BlogPageProps = {
  params: { locale: Locale }
}

export function generateMetadata({ params }: BlogPageProps): Metadata {
  return pageMetadata({
    title: 'Blog',
    description: 'Sabbath School notes, EGW spotlights, and Advent Study Hub app updates.',
    path: `/${params.locale}/blog`,
    image: seoImages.blog
  })
}

export default function BlogPage({ params }: BlogPageProps) {
  return (
    <>
      <HeroSlider kicker="Blog" title="Study notes and community updates." />
      <SectionWrapper>
        <div className="mt-2 grid gap-5 md:grid-cols-3">
          {posts.map((post) => (
            <Link key={post.slug} href={`/${params.locale}/blog/${post.slug}`} className="rounded-md border border-slate-200 bg-white p-5 shadow-card transition hover:-translate-y-1 dark:border-white/10 dark:bg-[#0f172a]">
              <p className="text-xs font-bold uppercase tracking-[0.16em] text-crimson">{post.category}</p>
              <h2 className="mt-4 text-xl font-bold text-ink dark:text-white">{post.title}</h2>
              <p className="mt-3 text-sm leading-6 text-muted dark:text-white/64">{post.excerpt}</p>
              <p className="mt-5 text-xs font-semibold text-muted dark:text-white/48">{post.date}</p>
            </Link>
          ))}
        </div>
      </SectionWrapper>
    </>
  )
}
