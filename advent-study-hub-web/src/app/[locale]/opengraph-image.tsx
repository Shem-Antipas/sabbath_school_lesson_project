import { ImageResponse } from 'next/og'

export const runtime = 'edge'
export const alt = 'Advent Study Hub Android app preview'
export const size = {
  width: 1200,
  height: 630
}
export const contentType = 'image/png'

const libraryImage = new URL('../../../public/images/hero-app-library.png', import.meta.url).toString()

export default function Image() {
  return new ImageResponse(
    (
      <div
        style={{
          width: '100%',
          height: '100%',
          display: 'flex',
          background: 'linear-gradient(135deg, #06275C 0%, #03142E 58%, #9B1C2E 100%)',
          color: '#ffffff',
          position: 'relative',
          overflow: 'hidden',
          fontFamily: 'Inter, Arial, sans-serif'
        }}
      >
        <div
          style={{
            position: 'absolute',
            inset: 0,
            background:
              'radial-gradient(circle at 80% 18%, rgba(255,255,255,0.22), transparent 28%), radial-gradient(circle at 12% 88%, rgba(200,154,58,0.2), transparent 26%)'
          }}
        />
        <div
          style={{
            display: 'flex',
            flexDirection: 'column',
            justifyContent: 'center',
            width: 690,
            padding: '76px 0 76px 78px',
            zIndex: 1
          }}
        >
          <div style={{ display: 'flex', fontSize: 27, letterSpacing: 7, color: 'rgba(255,255,255,0.72)', fontWeight: 700 }}>
            ANDROID STUDY APP
          </div>
          <div
            style={{
              display: 'flex',
              marginTop: 30,
              fontFamily: 'Georgia, Playfair Display, serif',
              fontSize: 82,
              lineHeight: 0.95,
              fontWeight: 700,
              letterSpacing: -1
            }}
          >
            Advent Study Hub
          </div>
          <div style={{ display: 'flex', marginTop: 28, maxWidth: 620, fontSize: 34, lineHeight: 1.25, color: 'rgba(255,255,255,0.84)' }}>
            Sabbath School lessons, Bible reading, hymns, notes, and offline resources.
          </div>
          <div style={{ display: 'flex', gap: 14, marginTop: 42 }}>
            {['Offline-ready', 'Adventech content', 'Android'].map((item) => (
              <div
                key={item}
                style={{
                  display: 'flex',
                  border: '1px solid rgba(255,255,255,0.28)',
                  borderRadius: 999,
                  padding: '10px 18px',
                  fontSize: 22,
                  color: 'rgba(255,255,255,0.86)'
                }}
              >
                {item}
              </div>
            ))}
          </div>
        </div>
        <div
          style={{
            position: 'absolute',
            right: 88,
            top: 48,
            width: 292,
            height: 534,
            borderRadius: 48,
            background: '#050816',
            padding: 10,
            boxShadow: '0 34px 90px rgba(0,0,0,0.46)',
            transform: 'rotate(6deg)',
            zIndex: 2,
            display: 'flex'
          }}
        >
          <div style={{ position: 'relative', display: 'flex', width: '100%', height: '100%', borderRadius: 38, overflow: 'hidden', background: '#ffffff' }}>
            <img src={libraryImage} alt="" style={{ width: '100%', height: '100%', objectFit: 'cover', objectPosition: '62% center' }} />
            <div style={{ position: 'absolute', top: 9, left: 88, width: 102, height: 22, borderRadius: 999, background: '#050816' }} />
          </div>
        </div>
      </div>
    ),
    size
  )
}
