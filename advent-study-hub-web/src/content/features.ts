import {
  BookOpen,
  CalendarDays,
  DownloadCloud,
  Globe2,
  Highlighter,
  LibraryBig,
  Music2,
  Sparkles
} from 'lucide-react'

export const features = [
  {
    slug: 'lessons',
    title: 'Sabbath School Lessons',
    icon: CalendarDays,
    accent: '#06275C',
    image: '/images/lesson.png',
    summary: 'Read adult lessons, Easy Reading, InVerse/Collegiate, and weekly study materials.',
    description:
      'Open the current Sabbath School lesson, move through daily readings, search lessons, and focus on the memory text. Lesson content comes from Adventech and can be browsed in English or Swahili when that content is available.',
    bullets: [
      'Adult Sabbath School lessons',
      'Easy Reading and InVerse/Collegiate where available',
      'English and Swahili lesson switching',
      'Saved lesson lists for easier offline access'
    ],
    faq: [
      ['Where does lesson content come from?', 'Lesson content is sourced from Adventech APIs and attributed on the website and in the app.'],
      ['Can I read lessons in every language?', 'Lessons can be browsed in English or Swahili when Adventech provides that content.']
    ]
  },
  {
    slug: 'kids-youth',
    title: 'Kids & Youth',
    icon: Sparkles,
    accent: '#2F80ED',
    image: '/images/kids-youth.png',
    summary: 'Find children and youth resources from the Study and Library areas.',
    description:
      'Children and youth materials are grouped so families, teachers, and young people can find the right study resource more quickly. Availability depends on the lesson resources provided by the source content.',
    bullets: [
      'Alive in Jesus resource discovery',
      'Youth and children lesson routing',
      'Teacher and student resources',
      'Study tab shortcuts'
    ],
    faq: [
      ['Is this a separate kids app?', 'No. Kids and youth resources live inside Advent Study Hub.'],
      ['Is every age group always available?', 'Availability depends on the children and youth resources provided for that period.']
    ]
  },
  {
    slug: 'egw',
    title: 'EGW Book Library',
    icon: LibraryBig,
    accent: '#C89A3A',
    image: '/images/egw.png',
    summary: 'Read Ellen G. White books with cover art, table-of-contents navigation, and saved progress.',
    description:
      'Browse EGW books, open a book’s table of contents, continue from where you stopped, and download selected books for later reading.',
    bullets: ['EGW book library', 'Book detail and table of contents', 'Continue reading support', 'Downloadable books'],
    faq: [
      ['Are EGW books available offline?', 'Downloaded EGW books can be kept locally in the app for later reading.'],
      ['Can I read EGW books on the website?', 'The website introduces the app. Full EGW reading is handled in the Android app.']
    ]
  },
  {
    slug: 'devotionals',
    title: 'Daily Devotionals',
    icon: BookOpen,
    accent: '#9B1C2E',
    image: '/images/devotional-cover.png',
    summary: 'Daily readings from devotional books, with downloadable books and date-based reading.',
    description:
      'Open a devotional book, read by date, and download devotionals you want to keep available from the Downloads tab.',
    bullets: ['Devotional library', 'Daily reading lists', 'Downloaded devotional books', 'Saved reading access'],
    faq: [
      ['Can I share a devotional link?', 'Devotional links can point people back toward the app reading experience.'],
      ['Do devotionals work offline?', 'Downloaded devotional books can be opened from local app storage.']
    ]
  },
  {
    slug: 'hymnal',
    title: 'Hymnal',
    icon: Music2,
    accent: '#9B1C2E',
    image: '/images/hymns.png',
    summary: 'Search hymns, read lyrics, save collections, and play bundled MIDI where available.',
    description:
      'Search hymns, browse topics, save favorites, build collections, and play MIDI audio for hymns that include supported audio files.',
    bullets: ['Bundled hymn collections', 'Search, topic filter, and sorting', 'Favorites and custom collections', 'MIDI audio for supported hymns'],
    faq: [
      ['Does every hymn have audio?', 'No. MIDI audio is available for hymns that include a supported audio file.'],
      ['Are hymnal languages the same as lesson languages?', 'No. Hymnal language collections are separate from Sabbath School lesson language support.']
    ]
  },
  {
    slug: 'bible',
    title: 'Bible Reader',
    icon: BookOpen,
    accent: '#06275C',
    image: '/images/bible.png',
    summary: 'Read Scripture with bundled Bible data, multiple versions, notes, and highlights.',
    description:
      'Read Scripture in the app, move by chapter and verse, keep Bible notes, and preview references while studying.',
    bullets: ['Bundled Bible versions', 'Chapter and verse navigation', 'Bible notes', 'Reference previews from notes'],
    faq: [
      ['Does Bible reading work offline?', 'Yes. The app includes bundled Bible datasets for local reading.'],
      ['Can I read the Bible on the website?', 'The website introduces the app. Bible reading is handled in the installed Android app.']
    ]
  },
  {
    slug: 'mission-stories',
    title: 'Mission Stories',
    icon: Globe2,
    accent: '#0F766E',
    image: '/images/mission-stories.png',
    summary: 'Adult, youth, and children mission quarterlies are available from the Library area.',
    description:
      'Open mission quarterlies from the Library area and read adult, youth, and children mission stories in the app.',
    bullets: ['Mission quarterly library', 'Mission reader screen', 'PDF cache support', 'Adult, youth, and children mission categories'],
    faq: [
      ['Can mission content be saved?', 'Downloaded mission resources can be kept for later reading when supported in the app.'],
      ['Is mission content part of Sabbath School lessons?', 'It is a separate Library resource in the app.']
    ]
  },
  {
    slug: 'downloads',
    title: 'Offline Downloads',
    icon: DownloadCloud,
    accent: '#243B55',
    image: '/images/egw-da.jpg',
    summary: 'Downloaded EGW books and devotionals are tracked in a dedicated Downloads tab.',
    description:
      'Use the Downloads tab to find saved EGW books and devotional books, then open them again for offline reading.',
    bullets: ['Downloaded EGW books', 'Downloaded devotionals', 'Saved reading progress', 'Offline reading access for saved books'],
    faq: [
      ['Does the Downloads tab include lessons?', 'The Downloads tab focuses on saved EGW books and devotionals.'],
      ['Where is downloaded content stored?', 'Downloaded reading resources are saved locally on your device.']
    ]
  },
  {
    slug: 'highlights-notes',
    title: 'Highlights & Notes',
    icon: Highlighter,
    accent: '#6E8EF5',
    image: '/images/highlights-cover.png',
    summary: 'Saved highlights, Bible notes, and signed-in sync support help preserve study work.',
    description:
      'Save highlights, write Bible notes, and sign in when you want your highlights, notes, and study progress to sync.',
    bullets: ['All highlights screen', 'Bible notes', 'Local reading activity', 'Optional sign-in sync'],
    faq: [
      ['Do I need to sign in to read?', 'No. Sign-in is presented for syncing highlights, notes, and study progress.'],
      ['What can be saved?', 'You can save highlights, Bible notes, and local reading progress.']
    ]
  }
] as const

export type Feature = (typeof features)[number]

export function getFeature(slug: string) {
  return features.find((feature) => feature.slug === slug)
}
