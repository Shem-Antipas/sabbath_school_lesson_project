import Link from 'next/link'
import type { AnchorHTMLAttributes, ReactNode } from 'react'
import { cn } from '@/lib/utils'

type ButtonLinkProps = AnchorHTMLAttributes<HTMLAnchorElement> & {
  href: string
  children: ReactNode
  variant?: 'primary' | 'secondary' | 'outline' | 'ghost'
}

export function ButtonLink({ className, href, variant = 'primary', children, ...props }: ButtonLinkProps) {
  const variants = {
    primary: 'bg-crimson text-white shadow-card hover:bg-[#7f1726]',
    secondary: 'bg-white text-navy shadow-card hover:bg-cream',
    outline: 'border border-white/25 text-white hover:bg-white/10',
    ghost: 'text-crimson hover:bg-crimson/5'
  }

  const classes = cn(
    'inline-flex min-h-12 items-center justify-center gap-2 rounded-md px-5 py-3 text-sm font-semibold transition focus:outline-none focus:ring-2 focus:ring-crimson focus:ring-offset-2',
    variants[variant],
    className
  )

  if (href.startsWith('http') || href.startsWith('mailto:')) {
    return (
      <a href={href} className={classes} {...props}>
        {children}
      </a>
    )
  }

  return (
    <Link href={href} className={classes} {...props}>
      {children}
    </Link>
  )
}
