export const posts = [
  {
    slug: 'how-to-prepare-for-sabbath-school',
    title: 'A simple weekly rhythm for Sabbath School study',
    excerpt:
      'A practical pattern for reading the lesson, revisiting the memory text, and arriving at Sabbath School ready to participate.',
    image: '/images/lesson.png',
    date: '2026-06-22',
    category: 'Sabbath School',
    body: [
      'A steady Sabbath School rhythm does not need to be complicated. Read the day once for the main idea, return to the memory text, then write one question you would be willing to discuss with your class.',
      'Advent Study Hub is designed around that simple pattern: open the current week, move through daily readings, and keep related Bible, EGW, devotional, and hymnal tools nearby.'
    ]
  },
  {
    slug: 'where-language-support-exists',
    title: 'Languages and resources in Advent Study Hub',
    excerpt:
      'A simple guide to the language options available in lessons, hymns, and Bible resources.',
    image: '/images/hero-app-library.png',
    date: '2026-06-22',
    category: 'App Notes',
    body: [
      'Language options depend on the resource you are using. Lessons can be browsed in English or Swahili when the source lesson content is available.',
      'The hymnal includes several language collections, including English, Kiswahili, Ekegusii, Gikuyu, Dholuo, and Old Hymn. Bible resources include Swahili and Luo files alongside several English translations.'
    ]
  },
  {
    slug: 'egw-reading-without-clutter',
    title: 'Reading EGW books without clutter',
    excerpt:
      'A quiet reader helps long-form devotional reading feel less like searching and more like staying with the text.',
    image: '/images/egw.png',
    date: '2026-06-22',
    category: 'EGW Library',
    body: [
      'Long-form devotional reading needs patience, typography, and a clear path back to where you stopped. Advent Study Hub keeps the EGW library close to the rest of the study flow so reading can continue without context switching.',
      'Install the Android app for the full EGW reading experience, including book navigation and saved progress.'
    ]
  }
] as const

export function getPost(slug: string) {
  return posts.find((post) => post.slug === slug)
}
