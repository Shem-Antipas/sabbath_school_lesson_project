type ScriptureQuoteProps = {
  quote: string
  cite: string
}

export function ScriptureQuote({ quote, cite }: ScriptureQuoteProps) {
  return (
    <figure className="mx-auto max-w-3xl text-center">
      <blockquote className="font-quote text-3xl italic leading-snug text-ink sm:text-4xl">
        “{quote}”
      </blockquote>
      <figcaption className="mt-5 text-sm font-semibold uppercase tracking-[0.18em] text-crimson">
        {cite}
      </figcaption>
    </figure>
  )
}
