import { defineConfig } from 'astro/config';

// Static output: builds to plain HTML/CSS/JS in dist/, deployable to any
// host (shared hosting via FTP, Vercel, Netlify, Cloudflare Pages, GitHub Pages, ...).
export default defineConfig({
  output: 'static',
});
