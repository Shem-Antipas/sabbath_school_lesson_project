// Cloudflare Worker Scheduled Handler — New Weekly Lesson Notification
// Requires secret: FIREBASE_SERVICE_ACCOUNT (full JSON from Firebase Admin SDK)
//
// Usage:
//   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
//   paste the entire service_account.json content

const API_BASE = 'https://sabbath-school.adventech.io/api/v2'

function isPrimaryQuarterly(id) {
  return /^\d{4}-\d{2}$/.test((id.replace('quarterlies/', '').split('/').pop() || ''))
}

function findCurrentLesson(lessons, now) {
  const pad = (n) => n.toString().padStart(2, '0')
  const dateStr = `${pad(now.getDate())}/${pad(now.getMonth() + 1)}/${now.getFullYear()}`
  for (const lesson of lessons) {
    const [sd, sm, sy] = lesson.startDate.split('/').map(Number)
    const [ed, em, ey] = lesson.endDate.split('/').map(Number)
    const start = new Date(sy, sm - 1, sd)
    const end = new Date(ey, em - 1, ed)
    if (now >= start && now <= end) return lesson
  }
  return null
}

// Encode a JWT (header + payload only; signature is added separately)
function base64UrlEncode(buf) {
  return btoa(String.fromCharCode(...new Uint8Array(buf)))
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
}

async function signRsaSha256(privKeyPem, data) {
  const pemHeader = '-----BEGIN PRIVATE KEY-----'
  const pemFooter = '-----END PRIVATE KEY-----'
  const b64 = privKeyPem
    .replace(pemHeader, '')
    .replace(pemFooter, '')
    .replace(/\s/g, '')
  const keyData = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0))

  const key = await crypto.subtle.importKey(
    'pkcs8',
    keyData.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  return crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, data)
}

async function getAccessToken(sa) {
  const now = Math.floor(Date.now() / 1000)
  const header = { alg: 'RS256', typ: 'JWT' }
  const payload = {
    iss: sa.client_email,
    sub: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    exp: now + 3600,
    iat: now,
  }

  const enc = (o) => base64UrlEncode(new TextEncoder().encode(JSON.stringify(o)))
  const message = `${enc(header)}.${enc(payload)}`
  const sig = await signRsaSha256(sa.private_key, new TextEncoder().encode(message))
  const jwt = `${message}.${base64UrlEncode(new Uint8Array(sig))}`

  const resp = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: jwt,
    }),
  })
  const data = await resp.json()
  if (!resp.ok) throw new Error(`OAuth failed: ${JSON.stringify(data)}`)
  return data.access_token
}

async function sendFcm(projectId, accessToken, lesson) {
  const lessonId = lesson.id.split('/').pop() || lesson.id
  const payload = `open_lesson|${lessonId}|${encodeURIComponent(lesson.title)}`
  const body = {
    message: {
      topic: 'all_users',
      notification: {
        title: 'New Lesson Available',
        body: `This week's lesson is ready: '${lesson.title}' — swipe to preview.`,
      },
      data: { payload },
    },
  }

  const resp = await fetch(
    `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(body),
    },
  )
  if (!resp.ok) {
    const text = await resp.text()
    throw new Error(`FCM HTTP v1 failed: ${resp.status} ${text}`)
  }
  return resp.json()
}

export async function scheduled(event, env, ctx) {
  const saJson = env.FIREBASE_SERVICE_ACCOUNT
  if (!saJson) {
    console.error('FIREBASE_SERVICE_ACCOUNT not set')
    return
  }
  let sa
  try { sa = JSON.parse(saJson) } catch (e) {
    console.error('Invalid FIREBASE_SERVICE_ACCOUNT JSON')
    return
  }

  const now = new Date()

  // 1. Fetch quarterlies
  const qResp = await fetch(`${API_BASE}/en/quarterlies/index.json`)
  const qData = await qResp.json()
  const quarterlies = (qData.quarterlies || qData).filter((q) =>
    isPrimaryQuarterly(typeof q === 'string' ? q : q.id)
  )
  if (quarterlies.length === 0) {
    console.warn('No primary quarterly found')
    return
  }

  quarterlies.sort((a, b) => b.id.localeCompare(a.id))
  const quarterly = quarterlies[0]
  const qid = quarterly.id.replace('quarterlies/', '').trim()

  // 2. Fetch its lessons
  const lResp = await fetch(`${API_BASE}/en/quarterlies/${qid}/index.json`)
  const lData = await lResp.json()
  const lessons = lData.lessons || lData

  // 3. Find current lesson
  const currentLesson = findCurrentLesson(lessons, now)
  if (!currentLesson) {
    console.warn('No lesson found for current date')
    return
  }

  const lessonId = currentLesson.id.split('/').pop() || currentLesson.id

  // 4. Check KV
  const lastNotified = await env.STATE_KV?.get('last_notified_lesson')
  if (lastNotified === `${qid}:${lessonId}`) {
    console.log(`Lesson ${lessonId} already notified`)
    return
  }

  // 5. Get OAuth2 token and send FCM
  try {
    const accessToken = await getAccessToken(sa)
    await sendFcm(sa.project_id, accessToken, currentLesson)
    console.log(`Sent notification: ${currentLesson.title} (${lessonId})`)
    await env.STATE_KV?.put('last_notified_lesson', `${qid}:${lessonId}`)
  } catch (e) {
    console.error(`FCM send failed: ${e.message}`)
  }
}
