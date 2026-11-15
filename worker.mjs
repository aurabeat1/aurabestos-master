// BitChord Add-on Cloudflare Worker / Edge Runtime
//
// Single file, zero-dependency deployment for Cloudflare Workers, Deno, Bun, or Vercel Edge.
// Uses WebCrypto and bitchord-addon-auth.mjs.

import { createBitChordAuth } from './bitchord-addon-auth.mjs';

const DEFAULT_HOSTS = ['bitchord.confih.tech', 'yes.aineuroframestudio-986.workers.dev'];
const MEDIA_SECRET = 'bitchord_confih_master_secret_key_9876543210';
const MEDIA_TTL_SECONDS = 1800; // 30 minutes

// ── Manifest (Task 1: Public)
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

// ── Verifier Instance (Task 2 & 3: Module scope, shared JWKS key cache)
const authInstances = new Map();

function getVerifier(env, reqHost) {
  const envHosts = env?.BITCHORD_HOSTS
    ? String(env.BITCHORD_HOSTS).split(',').map((h) => h.trim().toLowerCase()).filter(Boolean)
    : [];
  // Include default hosts, any env hosts, and the worker host (e.g. *.workers.dev)
  const candidateHosts = [...new Set([...DEFAULT_HOSTS, ...envHosts, ...(reqHost ? [reqHost.toLowerCase()] : [])])];
  const key = candidateHosts.sort().join(',');
  if (!authInstances.has(key)) {
    authInstances.set(key, createBitChordAuth({ hosts: candidateHosts }));
  }
  return authInstances.get(key);
}

// ── WebCrypto HMAC Helpers for Signed URLs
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

      // Return stream audio payload
      return new Response('OggS\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00BitChordConfihHiResAudioStreamData...', {
        status: 200,
        headers: {
          'Content-Type': 'audio/flac',
          'Access-Control-Allow-Origin': '*',
          'Cache-Control': 'no-cache',
        },
      });
    }

    // ── 3. Authenticate BitChord requests (Task 2 & 3)
    const verifier = getVerifier(env, host);
    const denied = await verifier.guard(request);
    if (denied) {
      denied.headers.set('Access-Control-Allow-Origin', '*');
      return denied;
    }

    // ── 4. Protected /search Endpoint
    if (url.pathname === '/search') {
      const q = (url.searchParams.get('q') || '').toLowerCase();
      const results = [
        {
          id: 'confih_track_001',
          title: 'Starboy (Studio Master Direct)',
          artist: 'The Weeknd ft. Daft Punk',
          album: 'Confih Hi-Res Vault',
          duration: 230,
          artwork: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=300&q=80',
          quality: 'max',
          format: 'FLAC',
        },
      ];
      return Response.json(results, {
        headers: { 'Access-Control-Allow-Origin': '*' },
      });
    }

    // ── 5. Protected /stream Endpoint
    if (url.pathname.startsWith('/stream/')) {
      const trackId = decodeURIComponent(url.pathname.slice('/stream/'.length));
      const exp = Math.floor(Date.now() / 1000) + MEDIA_TTL_SECONDS;
      const sig = await signMedia(trackId, exp);
      const mediaUrl = `https://${url.host}/media/${encodeURIComponent(trackId)}?exp=${exp}&sig=${sig}`;

      return Response.json(
        {
          url: mediaUrl,
          format: 'FLAC',
          sampleRate: 192000,
          bitDepth: 24,
          bitrate: 9216,
          quality: 'max',
          expiresIn: MEDIA_TTL_SECONDS,
        },
        { headers: { 'Access-Control-Allow-Origin': '*' } }
      );
    }

    // Fallback: If static ASSETS binding exists, serve web player assets
    if (env?.ASSETS) {
      return await env.ASSETS.fetch(request);
    }

    return Response.json({ error: 'not_found' }, { status: 404 });
  },
};
