import type { Config } from 'tailwindcss'

const config: Config = {
  darkMode: 'class',
  content: ['./src/**/*.{ts,tsx}', './messages/**/*.json'],
  theme: {
    extend: {
      colors: {
        navy: '#06275C',
        crimson: '#9B1C2E',
        cream: '#FDF8F0',
        gold: '#C89A3A',
        ink: '#1A1A2E',
        muted: '#6B7280'
      },
      fontFamily: {
        display: ['var(--font-poppins)', 'Poppins', 'ui-sans-serif', 'system-ui', 'sans-serif'],
        sans: ['var(--font-poppins)', 'Poppins', 'ui-sans-serif', 'system-ui', 'sans-serif'],
        quote: ['var(--font-poppins)', 'Poppins', 'ui-sans-serif', 'system-ui', 'sans-serif']
      },
      boxShadow: {
        card: '0 16px 40px rgba(6, 39, 92, 0.08)'
      }
    }
  },
  plugins: []
}

export default config
