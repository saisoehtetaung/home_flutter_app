# Cloudflare Worker: Supabase reverse proxy

Forwards Auth, REST, Realtime (WebSocket), Storage, and Functions from a
non-blocked hostname (e.g. `api.yourdomain.com`) to your Supabase project.

Full setup: [`docs/supabase-custom-domain.md`](../../docs/supabase-custom-domain.md).

```bash
npm install
# Edit wrangler.toml → SUPABASE_URL
npx wrangler deploy
```

Then set Flutter `SUPABASE_URL` to `https://api.yourdomain.com` and rebuild.
