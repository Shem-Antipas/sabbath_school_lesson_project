import { Hono } from 'hono'
import { cors } from 'hono/cors'

const app = new Hono()
const UPSTREAM = 'https://sabbath-school.adventech.io/api/v1'
const DEFAULT_EMBEDDING_MODEL = 'text-embedding-3-small'
const DEFAULT_ANSWER_MODEL = 'gpt-4o-mini'
const MAX_CONTEXT_CHARS = 12000

// 1. GLOBAL CORS
app.use('/*', cors({
  origin: '*',
  allowMethods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
}))

function requireEnv(c, key) {
  const value = c.env?.[key]
  if (!value) {
    throw new Error(`Missing required environment variable: ${key}`)
  }
  return value
}

function jsonError(c, message, status = 500, details) {
  return c.json({ error: message, ...(details ? { details } : {}) }, status)
}

function sanitizeQuestion(value) {
  return typeof value === 'string' ? value.trim() : ''
}

function normalizeLanguage(value) {
  const language = typeof value === 'string' ? value.trim().toLowerCase() : 'en'
  return language || 'en'
}

function buildContext(chunks) {
  let usedChars = 0
  const lines = []

  for (const chunk of chunks) {
    const sourceLabel = [chunk.source_type, chunk.reference || chunk.title]
      .filter(Boolean)
      .join(' | ')
    const header = `[${chunk.id}] ${sourceLabel}`
    const body = String(chunk.content || '').trim()
    if (!body) continue

    const entry = `${header}\n${body}`
    if (usedChars + entry.length > MAX_CONTEXT_CHARS) break
    lines.push(entry)
    usedChars += entry.length
  }

  return lines.join('\n\n---\n\n')
}

async function createEmbedding({ apiKey, model, input }) {
  const response = await fetch('https://api.openai.com/v1/embeddings', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ model, input }),
  })

  if (!response.ok) {
    const text = await response.text()
    throw new Error(`OpenAI embeddings request failed: ${response.status} ${text}`)
  }

  const data = await response.json()
  const embedding = data?.data?.[0]?.embedding
  if (!Array.isArray(embedding)) {
    throw new Error('OpenAI embeddings response did not include an embedding')
  }
  return embedding
}

async function matchStudyChunks({ supabaseUrl, serviceRoleKey, embedding, matchCount, language }) {
  const response = await fetch(`${supabaseUrl}/rest/v1/rpc/match_study_chunks`, {
    method: 'POST',
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      query_embedding: embedding,
      match_count: matchCount,
      filter_language: language,
    }),
  })

  if (!response.ok) {
    const text = await response.text()
    throw new Error(`Supabase match_study_chunks failed: ${response.status} ${text}`)
  }

  const chunks = await response.json()
  return Array.isArray(chunks) ? chunks : []
}

async function generateAnswer({ apiKey, model, question, language, chunks }) {
  const context = buildContext(chunks)
  if (!context) {
    return {
      answer: language === 'sw'
        ? 'Sijapata vifungu vinavyohusiana vya kutosha kujibu swali hili kwa uhakika.'
        : 'I could not find enough related study material to answer this confidently.',
      contextUsed: false,
    }
  }

  const systemPrompt = `You are Advent Study Hub's Bible study assistant. Answer only from the provided context. Cite every important claim using the chunk ids in square brackets. If the context does not support the answer, say so clearly. Keep the tone pastoral, concise, and study-focused. Match the user's language when possible.`

  const response = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model,
      temperature: 0.2,
      messages: [
        { role: 'system', content: systemPrompt },
        {
          role: 'user',
          content: `Language: ${language}\n\nQuestion:\n${question}\n\nRetrieved context:\n${context}`,
        },
      ],
    }),
  })

  if (!response.ok) {
    const text = await response.text()
    throw new Error(`OpenAI answer request failed: ${response.status} ${text}`)
  }

  const data = await response.json()
  const answer = data?.choices?.[0]?.message?.content?.trim()
  if (!answer) {
    throw new Error('OpenAI answer response did not include answer text')
  }

  return { answer, contextUsed: true }
}

// ---------------------------------------------------------
// AI STUDY ASSISTANT
// Matches: POST /ai/ask
// Body: { question, language?, matchCount?, sourceTypes? }
// ---------------------------------------------------------
app.post('/ai/ask', async (c) => {
  try {
    const body = await c.req.json().catch(() => ({}))
    const question = sanitizeQuestion(body.question)
    const language = normalizeLanguage(body.language)
    const requestedMatchCount = Number.parseInt(String(body.matchCount ?? '8'), 10)
    const matchCount = Number.isFinite(requestedMatchCount)
      ? Math.min(Math.max(requestedMatchCount, 3), 20)
      : 8
    const sourceTypes = Array.isArray(body.sourceTypes)
      ? body.sourceTypes.map((type) => String(type).trim()).filter(Boolean)
      : []

    if (!question) {
      return jsonError(c, 'Question is required', 400)
    }

    const openAiKey = requireEnv(c, 'OPENAI_API_KEY')
    const supabaseUrl = requireEnv(c, 'SUPABASE_URL').replace(/\/$/, '')
    const supabaseServiceRoleKey = requireEnv(c, 'SUPABASE_SERVICE_ROLE_KEY')
    const embeddingModel = c.env?.OPENAI_EMBEDDING_MODEL || DEFAULT_EMBEDDING_MODEL
    const answerModel = c.env?.OPENAI_ANSWER_MODEL || DEFAULT_ANSWER_MODEL

    const embedding = await createEmbedding({
      apiKey: openAiKey,
      model: embeddingModel,
      input: question,
    })

    const rawChunks = await matchStudyChunks({
      supabaseUrl,
      serviceRoleKey: supabaseServiceRoleKey,
      embedding,
      matchCount: sourceTypes.length ? Math.min(matchCount * 3, 50) : matchCount,
      language,
    })

    const chunks = sourceTypes.length
      ? rawChunks.filter((chunk) => sourceTypes.includes(chunk.source_type)).slice(0, matchCount)
      : rawChunks.slice(0, matchCount)

    const { answer, contextUsed } = await generateAnswer({
      apiKey: openAiKey,
      model: answerModel,
      question,
      language,
      chunks,
    })

    return c.json({
      answer,
      language,
      contextUsed,
      citations: chunks.map((chunk) => ({
        id: chunk.id,
        source_type: chunk.source_type,
        title: chunk.title,
        reference: chunk.reference,
        route: chunk.route,
        metadata: chunk.metadata || {},
        similarity: chunk.similarity,
        preview: String(chunk.content || '').slice(0, 240),
      })),
    })
  } catch (error) {
    console.error('AI ask failed:', error)
    return jsonError(c, 'AI assistant failed', 500, error.message)
  }
})

// ---------------------------------------------------------
// 2. SPECIFIC DAY CONTENT (Reader Screen)
// Matches: /quarterly/en/2026-01/01/01
// ---------------------------------------------------------
app.get('/quarterly/:lang/:quarterly/:lesson/:day', async (c) => {
  const { lang, quarterly, lesson, day } = c.req.param()
  const url = `${UPSTREAM}/${lang}/quarterlies/${quarterly}/lessons/${lesson}/days/${day}/read/index.json`

  console.log(`📖 Fetching Day Read: ${url}`)

  try {
    const response = await fetch(url)
    if (!response.ok) {
      return c.json({ error: 'Day content not found', status: response.status }, 404)
    }
    const data = await response.json()
    return c.json(data)
  } catch (e) {
    return c.json({ error: 'Proxy failed', details: e.message }, 500)
  }
})

// ---------------------------------------------------------
// 3. LESSON INDEX (List of Days for a week)
// Matches: /quarterly/en/2026-01/01
// ---------------------------------------------------------
app.get('/quarterly/:lang/:quarterly/:lesson', async (c) => {
  const { lang, quarterly, lesson } = c.req.param()
  const url = `${UPSTREAM}/${lang}/quarterlies/${quarterly}/lessons/${lesson}/index.json`

  console.log(`📑 Fetching Lesson Index: ${url}`)

  try {
    const response = await fetch(url)
    if (!response.ok) {
      return c.json({ error: 'Lesson index not found', status: response.status }, 404)
    }
    const data = await response.json()
    return c.json(data)
  } catch (e) {
    return c.json({ error: 'Proxy failed', details: e.message }, 500)
  }
})

// ---------------------------------------------------------
// 4. QUARTERLY INDEX (List of 13 Lessons)
// Matches: /quarterly/en/2026-01
// ---------------------------------------------------------
app.get('/quarterly/:lang/:quarterlyId', async (c) => {
  const { lang, quarterlyId } = c.req.param()
  const url = `${UPSTREAM}/${lang}/quarterlies/${quarterlyId}/index.json`

  console.log(`📚 Fetching Quarterly List: ${url}`)

  try {
    const response = await fetch(url)
    if (!response.ok) return c.json({ error: 'Quarterly not found' }, 404)
    const data = await response.json()
    return c.json(data)
  } catch (err) {
    return c.json({ error: 'Proxy Error', details: err.message }, 500)
  }
})

// ---------------------------------------------------------
// 5. MAIN QUARTERLY LIST (Home Screen)
// Matches: /quarterlies/en
// ---------------------------------------------------------
app.get('/quarterlies/:lang', async (c) => {
  const lang = c.req.param('lang')
  const url = `${UPSTREAM}/${lang}/quarterlies/index.json`

  try {
    const response = await fetch(url)
    const data = await response.json()
    return c.json(data)
  } catch (err) {
    return c.json({ error: 'Failed to load home screen', details: err.message }, 500)
  }
})

// ---------------------------------------------------------
// 6. IMAGE PROXY
// ---------------------------------------------------------
app.get('/proxy-image', async (c) => {
  const imageUrl = c.req.query('url')
  if (!imageUrl) return c.text('Missing URL', 400)

  try {
    const response = await fetch(imageUrl)
    const blob = await response.blob()
    return new Response(blob, {
      headers: {
        'Content-Type': response.headers.get('Content-Type') || 'image/png',
        'Access-Control-Allow-Origin': '*',
      },
    })
  } catch (e) {
    return c.text('Image fetch failed', 500)
  }
})

import { scheduled } from './scheduler.js'

export default {
  fetch: app.fetch,
  scheduled,
}
