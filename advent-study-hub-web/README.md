# Advent Study Hub Web

Official public website for the Advent Study Hub Android app.

## What is included

- Next.js App Router site under localized routes: `/en`, `/sw`, `/luo`, `/guz`, `/ki`
- Marketing pages: home, features, individual feature pages, about, download, FAQ, support
- Legal pages: privacy policy and terms
- Starter blog pages
- Deep-link preview pages:
  - `/[locale]/lessons/[quarter]/[week]`
  - `/[locale]/devotional/[date]`
- Android App Links placeholder at `public/.well-known/assetlinks.json`
- Reused app branding and feature imagery copied from the Flutter app

## Setup

```bash
npm install
npm run dev
```

Then open:

```text
http://localhost:3000/en
```

## Environment

Copy `.env.example` to `.env.local` and fill production values:

```bash
cp .env.example .env.local
```

Important values:

- `NEXT_PUBLIC_PLAY_STORE_URL`
- `NEXT_PUBLIC_SITE_URL`
- `NEXT_PUBLIC_FORMSPREE_ENDPOINT`
- `ADVENTECH_API_BASE`

## Before Launch

- Replace `YOUR_CERT_FINGERPRINT_HERE` in `public/.well-known/assetlinks.json`
- Confirm Android package name and Play Store URL
- Replace QR placeholder on `/download` with a generated Play Store QR code
- Connect devotional previews to the production devotional source
- Add final Play Store screenshots when available
- Review privacy policy and terms against final production data flows
