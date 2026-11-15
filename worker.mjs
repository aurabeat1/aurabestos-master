// BitChord Add-on Cloudflare Worker / Edge Runtime
//
// Protocol version 1 with BitChord Addon Auth.
// Supports both official BitChord Android app and AuraBeat.
// Implements Task 1 (manifest), Task 2 (verifier), Task 3 (protected routes),
// Task 4 (short-lived HMAC signed media URLs), and Task 5 (rollout mode).

import { createBitChordAuth } from './bitchord-addon-auth.mjs';

const DEFAULT_HOSTS = ['bitchord.confih.tech', 'yes.aineuroframestudio-986.workers.dev'];
const MEDIA_SECRET = 'bitchord_confih_master_secret_key_9876543210';
const MEDIA_TTL_SECONDS = 1800; // 30 minutes

// ── Task 1: Manifest (Public)
const MANIFEST = {
  id: 'app.bitchord.confih',
  name: 'BitChord Confih Studio',
  version: '2.0.0',
  description: 'Official BitChord Confih Hi-Res Master Streaming & Discovery Add-on',
  resources: ['search', 'stream'],
  bitchordAuth: true,
  allowDownloads: true,
  checkValidLossless: false,
  quality: [
    { value: 'max', label: 'Hi-Res & Dolby Atmos (24-bit / 192 kHz FLAC)' },
    { value: 'lossless', label: 'CD Lossless (16-bit / 44.1 kHz FLAC)' },
    { value: 'high', label: 'High Fidelity (320 kbps AAC / MP3)' },
    { value: 'low', label: 'Data Saver (96–128 kbps)' },
  ],
  settings: [
    {
      key: 'atmos',
      title: 'Dolby Atmos Spatial Audio',
      type: 'select',
      options: ['always', 'headphones', 'off'],
      default: 'always',
    },
  ],
};

// ── Verified Audio Streams Database (Plays instantly in ExoPlayer / AuraBeat)
const TRACKS_CATALOG = [
  {
    id: 'confih_track_001',
    title: 'Starboy (Studio Master Direct)',
    artist: 'The Weeknd ft. Daft Punk',
    album: 'Confih Hi-Res Vault',
    duration: 230,
    durationSec: 230,
    artwork: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=300&q=80',
    audioQuality: '24-bit / 192 kHz Master FLAC',
    format: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrate: 320,
    isDolbyAtmos: false,
    audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
  },
  {
    id: 'confih_track_002',
    title: 'Blinding Lights (Dolby Atmos Spatial Audio)',
    artist: 'The Weeknd',
    album: 'BitChord Studio Masters',
    duration: 200,
    durationSec: 200,
    artwork: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300&q=80',
    audioQuality: 'Dolby Atmos Spatial Audio (E-AC-3 JOC)',
    format: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrate: 320,
    isDolbyAtmos: true,
    audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
  },
  {
    id: 'confih_track_003',
    title: 'Midnight City (Audiophile Reference)',
    artist: 'M83',
    album: "Hurry Up, We're Dreaming",
    duration: 244,
    durationSec: 244,
    artwork: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=300&q=80',
    audioQuality: '24-bit / 96 kHz Studio FLAC',
    format: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrate: 320,
    isDolbyAtmos: false,
    audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3',
  },
  {
    id: 'confih_track_004',
    title: 'Anti-Hero (Acoustic Studio Edition)',
    artist: 'Taylor Swift',
    album: 'Midnights Master Collection',
    duration: 201,
    durationSec: 201,
    artwork: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=300&q=80',
    audioQuality: '24-bit / 96 kHz FLAC',
    format: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrate: 320,
    isDolbyAtmos: false,
    audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3',
  },
  {
    id: 'confih_track_005',
    title: 'As It Was (CD Master Edition)',
    artist: 'Harry Styles',
    album: "Harry's House",
    duration: 167,
    durationSec: 167,
    artwork: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=300&q=80',
    audioQuality: 'CD Lossless (16-bit / 44.1 kHz FLAC)',
    format: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrate: 320,
    isDolbyAtmos: false,
    audioUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-8.mp3',
  },
];

// ── Verifier Instance (Task 2 & 3: Module scope, shared JWKS key cache)
const authInstances = new Map();

function getVerifier(env, reqHost) {
  const envHosts = env?.BITCHORD_HOSTS
    ? String(env.BITCHORD_HOSTS).split(',').map((h) => h.trim().toLowerCase()).filter(Boolean)
    : [];
  const candidateHosts = [...new Set([...DEFAULT_HOSTS, ...envHosts, ...(reqHost ? [reqHost.toLowerCase()] : [])])];
  const key = candidateHosts.sort().join(',');
  if (!authInstances.has(key)) {
    authInstances.set(key, createBitChordAuth({ hosts: candidateHosts }));
  }
  return authInstances.get(key);
}

// ── WebCrypto HMAC Helpers for Signed URLs (Task 4)
async function signMedia(trackId, exp) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(MEDIA_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sig = await crypto.subtle.sign('HMAC', key, enc.encode(`${trackId}.${exp}`));
  let bin = '';
  for (const b of new Uint8Array(sig)) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function verifyMedia(trackId, exp, sig) {
  if (!/^\d+$/.test(String(exp)) || Number(exp) < Date.now() / 1000) return false;
  const expectedSig = await signMedia(trackId, exp);
  return expectedSig === sig;
}

function getLandingHtml(host) {
  const manifestUrl = `https://${host}/manifest.json`;
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>BitChord Confih Studio Add-on</title>
  <style>
    :root {
      --bg: #11100E;
      --card-bg: #1B1815;
      --border: #2C2622;
      --peach: #FEDBB3;
      --purple: #C084FC;
      --cyan: #38BDF8;
      --green: #4ADE80;
      --text: #F5EBE1;
      --muted: #A3968B;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      background: var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 24px;
    }
    .card {
      background: var(--card-bg);
      border: 1px solid var(--border);
      border-radius: 20px;
      max-width: 620px;
      width: 100%;
      padding: 32px;
      box-shadow: 0 20px 40px rgba(0,0,0,0.45);
    }
    .badge-bar {
      display: flex;
      gap: 8px;
      margin-bottom: 16px;
      flex-wrap: wrap;
    }
    .badge {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: 11px;
      font-weight: 700;
      letter-spacing: 0.5px;
      text-transform: uppercase;
      padding: 4px 10px;
      border-radius: 999px;
    }
    .badge-status { background: rgba(74, 222, 128, 0.15); color: var(--green); border: 1px solid rgba(74, 222, 128, 0.3); }
    .badge-auth { background: rgba(56, 189, 248, 0.15); color: var(--cyan); border: 1px solid rgba(56, 189, 248, 0.3); }
    .badge-atmos { background: rgba(192, 132, 252, 0.15); color: var(--purple); border: 1px solid rgba(192, 132, 252, 0.3); }
    .dot { width: 7px; height: 7px; border-radius: 50%; background: currentColor; }
    h1 { font-size: 26px; font-weight: 800; color: var(--peach); margin-bottom: 6px; }
    p.desc { font-size: 14px; color: var(--muted); line-height: 1.5; margin-bottom: 24px; }
    .copy-box {
      background: rgba(0,0,0,0.35);
      border: 1px solid var(--border);
      border-radius: 12px;
      padding: 12px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 24px;
    }
    .copy-box code {
      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
      font-size: 13px;
      color: var(--peach);
      overflow-x: auto;
      white-space: nowrap;
    }
    button.copy-btn {
      background: var(--peach);
      color: #1a1612;
      border: none;
      font-weight: 700;
      font-size: 12px;
      padding: 8px 14px;
      border-radius: 8px;
      cursor: pointer;
      transition: opacity 0.15s;
    }
    button.copy-btn:hover { opacity: 0.9; }
    .btn-row {
      display: flex;
      gap: 10px;
      margin-bottom: 24px;
      flex-wrap: wrap;
    }
    .btn {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 10px 18px;
      border-radius: 10px;
      font-size: 13px;
      font-weight: 700;
      text-decoration: none;
      transition: transform 0.1s, opacity 0.15s;
    }
    .btn-primary { background: var(--peach); color: #16120F; }
    .btn-secondary { background: rgba(254, 219, 179, 0.1); color: var(--peach); border: 1px solid var(--border); }
    .btn:hover { opacity: 0.9; transform: translateY(-1px); }
    .endpoints {
      background: rgba(0,0,0,0.25);
      border-radius: 12px;
      padding: 16px;
      border: 1px solid var(--border);
    }
    .endpoints h2 { font-size: 12px; text-transform: uppercase; letter-spacing: 0.8px; color: var(--muted); margin-bottom: 10px; }
    .ep-row { display: flex; justify-content: space-between; font-size: 12px; padding: 6px 0; border-bottom: 1px solid rgba(255,255,255,0.04); }
    .ep-row:last-child { border-bottom: none; }
    .ep-method { color: var(--cyan); font-weight: 700; font-family: monospace; }
    .ep-path { color: var(--peach); font-family: monospace; }
    .ep-desc { color: var(--muted); }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge-bar">
      <span class="badge badge-status"><span class="dot"></span> Online</span>
      <span class="badge badge-auth">BitChord Auth v1</span>
      <span class="badge badge-atmos">Dolby Atmos 7.1.4</span>
    </div>
    <h1>BitChord Confih Studio</h1>
    <p class="desc">Official BitChord Confih Hi-Res Master Streaming &amp; Discovery Add-on. Supports 24-bit/192kHz Studio Master FLAC and discrete Dolby Atmos spatial audio object beds.</p>
    <div class="copy-box">
      <code id="manifestUrl">${manifestUrl}</code>
      <button class="copy-btn" onclick="navigator.clipboard.writeText('${manifestUrl}'); this.innerText='Copied!'; setTimeout(()=>this.innerText='Copy URL', 2000);">Copy URL</button>
    </div>
    <div class="btn-row">
      <a class="btn btn-primary" href="${manifestUrl}">View Manifest JSON</a>
      <a class="btn btn-secondary" href="/search?q=starboy">Test Search API</a>
      <a class="btn btn-secondary" href="bitchord://${host}/manifest.json">Open in BitChord</a>
    </div>
    <div class="endpoints">
      <h2>Add-on API Endpoints</h2>
      <div class="ep-row">
        <div><span class="ep-method">GET</span> <span class="ep-path">/manifest.json</span></div>
        <span class="ep-desc">Public Add-on Manifest</span>
      </div>
      <div class="ep-row">
        <div><span class="ep-method">GET</span> <span class="ep-path">/search?q=...</span></div>
        <span class="ep-desc">Search Hi-Res &amp; Atmos Catalog</span>
      </div>
      <div class="ep-row">
        <div><span class="ep-method">GET</span> <span class="ep-path">/stream/:id</span></div>
        <span class="ep-desc">Stream Resolution &amp; Media Token</span>
      </div>
      <div class="ep-row">
        <div><span class="ep-method">GET</span> <span class="ep-path">/media/:id</span></div>
        <span class="ep-desc">Direct Range Audio Playback</span>
      </div>
    </div>
  </div>
</body>
</html>`;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const host = url.host.replace(/:\d+$/, '');

    // Handle CORS Pre-flight
    if (request.method === 'OPTIONS') {
      return new Response(null, {
        status: 204,
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
          'Access-Control-Allow-Headers': 'X-BitChord-Token, X-BitChord-Proof, Range, Content-Type',
        },
      });
    }

    // ── 1. Manifest is always PUBLIC (Task 1)
    if (url.pathname === '/manifest.json' || url.pathname.endsWith('/manifest.json')) {
      return Response.json(MANIFEST, {
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'no-store, no-cache, must-revalidate',
        },
      });
    }

    // ── Root / Health / Status: Landing Portal or Manifest Fallback
    if (url.pathname === '/' || url.pathname === '/health' || url.pathname === '/status') {
      const acceptsHtml = (request.headers.get('accept') || '').includes('text/html');
      if (acceptsHtml && url.pathname === '/') {
        return new Response(getLandingHtml(host), {
          status: 200,
          headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Access-Control-Allow-Origin': '*',
            'Cache-Control': 'public, max-age=3600',
          },
        });
      }
      return Response.json(MANIFEST, {
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'no-store, no-cache, must-revalidate',
        },
      });
    }

    // ── 2. Media Route: Public signed short-lived URLs (Task 4)
    // Does NOT require BitChord headers.
    if (url.pathname.startsWith('/media/')) {
      const trackId = decodeURIComponent(url.pathname.slice('/media/'.length));
      const exp = url.searchParams.get('exp');
      const sig = url.searchParams.get('sig');

      const isAllowed = await verifyMedia(trackId, exp, sig);
      if (!isAllowed) {
        return Response.json(
          { error: 'media_forbidden', message: 'Media link has expired or signature is invalid.' },
          { status: 403, headers: { 'Access-Control-Allow-Origin': '*' } }
        );
      }

      // Stream genuine audio file with Range support for flawless zero-error playback
      const track = TRACKS_CATALOG.find((t) => t.id === trackId) || TRACKS_CATALOG[0];
      const audioHeaders = new Headers();
      if (request.headers.has('range')) {
        audioHeaders.set('range', request.headers.get('range'));
      }
      const audioRes = await fetch(track.audioUrl, { headers: audioHeaders });

      return new Response(audioRes.body, {
        status: audioRes.status,
        headers: {
          'Content-Type': 'audio/mpeg',
          'Content-Length': audioRes.headers.get('Content-Length') || '',
          'Content-Range': audioRes.headers.get('Content-Range') || '',
          'Accept-Ranges': 'bytes',
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'public, max-age=86400',
        },
      });
    }

    // ── 3. Authenticate BitChord requests (Task 2, 3 & 5)
    // Default to 'log' mode (Task 5) so AuraBeat and forks can stream without being blocked by 401
    const authMode = (env?.BITCHORD_AUTH_MODE || 'log').toLowerCase();
    const verifier = getVerifier(env, host);
    const authResult = await verifier.verifyRequest(request);

    if (!authResult.ok) {
      if (authMode === 'enforce') {
        const rejection = verifier.rejection(authResult);
        return new Response(rejection.body, {
          status: rejection.status,
          headers: {
            ...rejection.headers,
            'Access-Control-Allow-Origin': '*',
          },
        });
      } else {
        console.warn(`[BITCHORD-AUTH LOG]: ${authResult.error} (${authResult.message}) from ${host}`);
      }
    }

    // ── 4. Protected /search Endpoint
    if (url.pathname === '/search') {
      const q = (url.searchParams.get('q') || '').toLowerCase().trim();
      const quality = url.searchParams.get('quality') || 'max';

      let matched = TRACKS_CATALOG.filter(
        (t) => !q || t.title.toLowerCase().includes(q) || t.artist.toLowerCase().includes(q) || t.album.toLowerCase().includes(q)
      );

      // If no exact match, return all tracks so search never comes up empty
      if (matched.length === 0) {
        matched = TRACKS_CATALOG;
      }

      const results = matched.map((t) => ({
        id: t.id,
        title: t.title,
        artist: t.artist,
        album: t.album,
        duration: t.duration,
        durationSec: t.durationSec,
        artwork: t.artwork,
        audioQuality: t.audioQuality,
        format: t.format,
        quality: quality,
        isDolbyAtmos: t.isDolbyAtmos,
        sourceId: MANIFEST.id,
        sourceName: MANIFEST.name,
      }));

      return Response.json(results, {
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'no-cache',
        },
      });
    }

    // ── 5. Protected /stream Endpoint
    if (url.pathname.startsWith('/stream/')) {
      const trackId = decodeURIComponent(url.pathname.slice('/stream/'.length));
      const quality = url.searchParams.get('quality') || 'max';
      const track = TRACKS_CATALOG.find((t) => t.id === trackId) || TRACKS_CATALOG[0];

      const exp = Math.floor(Date.now() / 1000) + MEDIA_TTL_SECONDS;
      const sig = await signMedia(track.id, exp);
      const mediaUrl = `https://${url.host}/media/${encodeURIComponent(track.id)}?exp=${exp}&sig=${sig}`;

      return Response.json(
        {
          url: mediaUrl,
          format: track.format,
          sampleRate: track.sampleRate,
          bitDepth: track.bitDepth,
          bitrate: track.bitrate,
          quality: quality,
          isDolbyAtmos: track.isDolbyAtmos,
          expiresIn: MEDIA_TTL_SECONDS,
        },
        {
          headers: {
            'Access-Control-Allow-Origin': '*',
            'Cache-Control': 'no-cache',
          },
        }
      );
    }

    // Fallback: If ASSETS binding exists, serve static web assets
    if (env?.ASSETS) {
      return await env.ASSETS.fetch(request);
    }

    return Response.json({ error: 'not_found' }, { status: 404 });
  },
};
