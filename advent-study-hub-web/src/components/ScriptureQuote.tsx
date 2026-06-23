import { BookOpen } from 'lucide-react'

type ScriptureQuoteProps = {
  quote: string
  cite: string
}

export function ScriptureQuote({ quote, cite }: ScriptureQuoteProps) {
  return (
    <figure className="relative mx-auto max-w-5xl overflow-hidden rounded-md bg-cream px-6 py-14 text-center dark:bg-white/5 sm:px-10 lg:px-16">
      <BookOpen className="absolute left-1/2 top-1/2 h-56 w-56 -translate-x-1/2 -translate-y-1/2 text-crimson/5 dark:text-white/5" aria-hidden />
      <blockquote className="relative font-quote text-4xl font-semibold italic leading-tight text-ink sm:text-5xl lg:text-6xl">
        “{quote}”
      </blockquote>
      <figcaption className="relative mt-6 text-sm font-semibold uppercase tracking-[0.18em] text-crimson">
        {cite}
      </figcaption>
    </figure>
  )
}
