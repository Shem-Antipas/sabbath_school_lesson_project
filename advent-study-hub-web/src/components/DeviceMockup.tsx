import Image from 'next/image'
import { cn } from '@/lib/utils'

type DeviceMockupProps = {
  src: string
  alt: string
  className?: string
  imageClassName?: string
  priority?: boolean
  sizes?: string
  caption?: string
}

export function DeviceMockup({
  src,
  alt,
  className,
  imageClassName,
  priority = false,
  sizes = '(max-width: 768px) 78vw, 22rem',
  caption
}: DeviceMockupProps) {
  return (
    <figure className={cn('relative mx-auto w-full max-w-[21rem]', className)}>
      <div className="rounded-[2.2rem] bg-slate-950 p-2 shadow-2xl ring-1 ring-white/15">
        <div className="relative aspect-[9/19] overflow-hidden rounded-[1.65rem] bg-slate-100">
          <div className="absolute left-1/2 top-2 z-10 h-5 w-24 -translate-x-1/2 rounded-full bg-slate-950/95" />
          <Image
            src={src}
            alt={alt}
            fill
            sizes={sizes}
            priority={priority}
            className={cn('object-cover', imageClassName)}
          />
        </div>
      </div>
      <div className="pointer-events-none absolute -bottom-5 left-1/2 h-8 w-3/4 -translate-x-1/2 rounded-full bg-slate-950/20 blur-xl" />
      {caption ? (
        <figcaption className="mt-5 text-center text-sm font-semibold leading-6 text-muted">
          {caption}
        </figcaption>
      ) : null}
    </figure>
  )
}
