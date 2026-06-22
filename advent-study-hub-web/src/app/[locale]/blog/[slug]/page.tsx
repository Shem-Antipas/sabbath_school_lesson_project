import type { Metadata } from 'next'
import { notFound } from 'next/navigation'
import { HeroSlider } from '@/components/HeroSlider'
import { SectionWrapper } from '@/components/SectionWrapper'
import { getPost, posts } from '@/content/blog'
import type { Locale } from '@/lib/i18n'
import { pageMetadata } from '@/lib/seo'

type BlogPostPageProps = {
  params: { locale: Locale; slug: string }
}

export function generateStaticParams() {
  return posts.map((post) => ({ slug: post.slug }))
}

export function generateMetadata({ params }: BlogPostPageProps): Metadata {
  const post = getPost(params.slug)

  if (!post) {
    return {}
  }

  return pageMetadata({
    title: post.title,
    description: post.excerpt,
    path: `/${params.locale}/blog/${post.slug}`
  })
}

export default function BlogPostPage({ params }: BlogPostPageProps) {
  const post = getPost(params.slug)

  if (!post) {
    notFound()
  }

  return (
    <>
      <HeroSlider compact kicker={post.category} title={post.title} body={post.excerpt} />
      <SectionWrapper>
        <article className="mx-auto max-w-3xl">
        <p className="text-sm font-semibold uppercase tracking-[0.18em] text-crimson">{post.category}</p>
        <p className="mt-4 text-sm text-muted dark:text-white/56">{post.date}</p>
        <div className="mt-10 space-y-6 text-lg leading-8 text-muted">
          {post.body.map((paragraph) => (
            <p key={paragraph} className="dark:text-white/68">{paragraph}</p>
          ))}
        </div>
      </article>
      </SectionWrapper>
    </>
  )
}
