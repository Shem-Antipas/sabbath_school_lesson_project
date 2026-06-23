import type { ReactNode } from 'react'

type SectionWrapperProps = {
  children: ReactNode
  tone?: 'white' | 'cream' | 'navy'
  className?: string
}

export function SectionWrapper({ children, tone = 'white', className = '' }: SectionWrapperProps) {
  const tones = {
    white: 'bg-white text-ink dark:bg-[#070b12] dark:text-white',
    cream: 'bg-cream text-ink dark:bg-[#0c1220] dark:text-white',
    navy: 'bg-navy text-white dark:bg-black'
  }

  return (
    <section className={`section-curve relative isolate ${tones[tone]} ${className}`}>
      <div className="relative z-10 mx-auto w-full max-w-6xl px-4 py-16 sm:px-6 lg:px-8 lg:py-24">{children}</div>
    </section>
  )
}
