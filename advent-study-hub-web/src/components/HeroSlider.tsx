'use client'

import Image from 'next/image'
import Link from 'next/link'
import { ArrowLeft, ArrowRight } from 'lucide-react'
import { useEffect, useState } from 'react'
import { cn } from '@/lib/utils'

type HeroSlide = {
  src: string
  alt: string
  position?: string
}

type HeroSliderProps = {
  kicker?: string
  title: string
  body?: string
  primaryHref?: string
  primaryLabel?: string
  secondaryHref?: string
  secondaryLabel?: string
  slides?: readonly HeroSlide[]
  compact?: boolean
}

const defaultSlides = [
  {
    src: '/images/hero-app-home.png',
    alt: 'Advent Study Hub home screen shown on a phone.',
    position: 'object-[70%_center]'
  },
  {
    src: '/images/hero-app-library.png',
    alt: 'Advent Study Hub library screen shown on a phone.',
    position: 'object-[64%_center]'
  }
] as const

export function HeroSlider({
  kicker = 'Advent Study Hub',
  title,
  body,
  primaryHref,
  primaryLabel,
  secondaryHref,
  secondaryLabel,
  slides = defaultSlides,
  compact = false
}: HeroSliderProps) {
  const [active, setActive] = useState(0)

  useEffect(() => {
    if (slides.length < 2) {
      return
    }

    const timer = window.setInterval(() => {
      setActive((value) => (value + 1) % slides.length)
    }, 6500)

    return () => window.clearInterval(timer)
  }, [slides.length])

  function previousSlide() {
    setActive((value) => (value - 1 + slides.length) % slides.length)
  }

  function nextSlide() {
    setActive((value) => (value + 1) % slides.length)
  }

  return (
    <section className="relative isolate overflow-hidden bg-black text-white">
      {slides.map((slide, index) => (
        <Image
          key={slide.src}
          src={slide.src}
          alt={slide.alt}
          fill
          sizes="(max-width: 768px) 100vw, (max-width: 1440px) 100vw, 1440px"
          priority={index === 0}
          className={cn(
            'absolute inset-0 -z-20 object-cover transition-opacity duration-700',
            slide.position,
            index === active ? 'opacity-100' : 'opacity-0'
          )}
        />
      ))}
      <div className="absolute inset-0 -z-10 bg-[linear-gradient(90deg,rgba(0,0,0,0.72)_0%,rgba(3,16,44,0.56)_43%,rgba(3,16,44,0.16)_74%,rgba(3,16,44,0)_100%)]" />
      <div
        className={cn(
          'mx-auto flex max-w-6xl items-center px-4 sm:px-6 lg:px-8',
          compact
            ? 'min-h-[22rem] py-12 sm:min-h-[24rem] sm:py-14 lg:min-h-[28rem]'
            : 'min-h-[24rem] py-12 sm:min-h-[28rem] sm:py-14 lg:min-h-[32rem]'
        )}
      >
        <div className="max-w-lg sm:max-w-xl">
          <p className="text-xs font-semibold uppercase tracking-[0.16em] text-white/70 sm:text-sm sm:tracking-[0.18em]">{kicker}</p>
          <h1
            className={cn(
              'mt-3 font-display font-bold leading-tight sm:mt-4',
              compact ? 'text-3xl sm:text-4xl' : 'text-3xl sm:text-4xl lg:text-5xl'
            )}
          >
            {title}
          </h1>
          {body ? (
            <p className="mt-4 max-w-xl overflow-hidden text-base leading-7 text-white/78 [display:-webkit-box] [-webkit-box-orient:vertical] [-webkit-line-clamp:2] sm:overflow-visible sm:text-lg sm:leading-8 sm:[display:block]">
              {body}
            </p>
          ) : null}
          {(primaryHref && primaryLabel) || (secondaryHref && secondaryLabel) ? (
            <div className="mt-6 flex flex-col gap-3 sm:flex-row">
              {primaryHref && primaryLabel ? (
                <Link
                  href={primaryHref}
                  className="inline-flex min-h-11 items-center justify-center rounded-md bg-crimson px-4 py-2.5 text-sm font-semibold text-white shadow-card transition hover:bg-[#7f1726] sm:min-h-12 sm:px-5 sm:py-3"
                >
                  {primaryLabel}
                </Link>
              ) : null}
              {secondaryHref && secondaryLabel ? (
                <Link
                  href={secondaryHref}
                  className="inline-flex min-h-11 items-center justify-center rounded-md border border-white/25 px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-white/10 sm:min-h-12 sm:px-5 sm:py-3"
                >
                  {secondaryLabel}
                </Link>
              ) : null}
            </div>
          ) : null}
        </div>
      </div>

      {slides.length > 1 ? (
        <div className="absolute bottom-5 left-1/2 flex -translate-x-1/2 items-center gap-3 rounded-full bg-black/35 px-3 py-2 backdrop-blur">
          <button
            type="button"
            className="flex h-9 w-9 items-center justify-center rounded-full text-white transition hover:bg-white/15"
            aria-label="Previous banner image"
            onClick={previousSlide}
          >
            <ArrowLeft className="h-4 w-4" aria-hidden />
          </button>
          {slides.map((slide, index) => (
            <button
              key={slide.src}
              type="button"
              className={cn('h-2.5 rounded-full transition-all', index === active ? 'w-8 bg-white' : 'w-2.5 bg-white/45')}
              aria-label={`Show banner image ${index + 1}`}
              aria-pressed={index === active}
              onClick={() => setActive(index)}
            />
          ))}
          <button
            type="button"
            className="flex h-9 w-9 items-center justify-center rounded-full text-white transition hover:bg-white/15"
            aria-label="Next banner image"
            onClick={nextSlide}
          >
            <ArrowRight className="h-4 w-4" aria-hidden />
          </button>
        </div>
      ) : null}
    </section>
  )
}
