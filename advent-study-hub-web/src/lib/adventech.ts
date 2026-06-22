type AdventechLesson = {
  title?: string
  name?: string
  description?: string
  memory_text?: string
  memoryText?: string
  start_date?: string
  end_date?: string
  days?: Array<{ title?: string; date?: string; name?: string }>
}

const apiBase = process.env.ADVENTECH_API_BASE ?? 'https://sabbath-school.adventech.io/api/v3'

export async function getLessonPreview(locale: string, quarter: string, week: string) {
  try {
    const response = await fetch(
      `${apiBase}/${locale}/quarterlies/${quarter}/lessons/${week}`,
      { next: { revalidate: 86400 } }
    )

    if (!response.ok) {
      return null
    }

    return (await response.json()) as AdventechLesson
  } catch {
    return null
  }
}
