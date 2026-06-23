import { BookOpenCheck, DownloadCloud, LibraryBig } from 'lucide-react'

const trustItems = [
  { label: '5 core study areas', detail: 'Lessons, Bible, Library, Downloads, Profile', icon: BookOpenCheck },
  { label: 'Offline-ready', detail: 'Saved books and devotionals stay close', icon: DownloadCloud },
  { label: 'Content attribution', detail: 'Lesson resources sourced from Adventech', icon: LibraryBig }
] as const

export function TrustStrip() {
  return (
    <div className="mx-auto mb-12 grid max-w-5xl gap-3 rounded-md border border-slate-200 bg-white/90 p-3 shadow-card dark:border-white/10 dark:bg-[#0f172a] sm:grid-cols-3">
      {trustItems.map((item) => {
        const Icon = item.icon
        return (
          <div key={item.label} className="flex gap-3 rounded-md bg-cream p-4 dark:bg-white/5">
            <Icon className="mt-0.5 h-5 w-5 flex-none text-crimson" aria-hidden />
            <div>
              <p className="text-sm font-extrabold text-ink dark:text-white">{item.label}</p>
              <p className="mt-1 text-xs leading-5 text-muted dark:text-white/64">{item.detail}</p>
            </div>
          </div>
        )
      })}
    </div>
  )
}
