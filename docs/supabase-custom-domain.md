# Supabase Custom Domain / Reverse Proxy (Myanmar & blocked networks)

Myanmar ISPs (and some other networks) block `*.supabase.co`. Pointing the Flutter
app at that host fails DNS or TCP even when the device has internet.

**For Myanmar, use Option B (Cloudflare Worker).** Option A (official Custom
Domains) still CNAMEs to Supabase edge IPs, so it often remains blocked if the
ISP filters by IP or SNI. A vanity subdomain (`*.supabase.co`) does **not** help.

---

## Option B — Cloudflare Worker reverse proxy (recommended)

The phone only talks to Cloudflare (`api.yourdomain.com`). The Worker fetches
your real project (`https://YOUR_PROJECT_REF.supabase.co`) from Cloudflare’s
network, which is not blocked on the device.

### 1. Deploy the Worker in this repo

```powershell
cd infra\cloudflare-supabase-proxy
npm install
```

Edit `wrangler.toml` and set your real project URL (the blocked origin — only
the Worker uses it):

```toml
[vars]
SUPABASE_URL = "https://YOUR_PROJECT_REF.supabase.co"
```

Deploy:

```powershell
npx wrangler login
npx wrangler deploy
```

After deploy, Wrangler prints a `*.workers.dev` URL. You can smoke-test that
host first, then attach your own domain.

### 2. Attach a custom hostname

1. In [Cloudflare Dashboard](https://dash.cloudflare.com) → **Workers & Pages** →
   your `supabase-proxy` worker → **Settings** → **Domains & Routes** (or
   **Triggers** → **Custom Domains**), add `api.yourdomain.com`.
2. Or uncomment and fill `[[routes]]` in `wrangler.toml`, then redeploy:

   ```toml
   [[routes]]
   pattern = "api.yourdomain.com/*"
   zone_name = "yourdomain.com"
   ```

DNS for that hostname must be **proxied** (orange cloud) so clients never
resolve to Supabase IPs.

### 3. Smoke-test

```powershell
curl.exe -i https://api.yourdomain.com/__health
curl.exe -i https://api.yourdomain.com/rest/v1/ -H "apikey: YOUR_SUPABASE_PUBLISHABLE_KEY" -H "Authorization: Bearer YOUR_SUPABASE_PUBLISHABLE_KEY"
```

`/__health` should return JSON from the Worker (`status: ok`). The `/rest/v1/`
call should reach PostgREST (even an empty table list / RLS error is fine —
that means the proxy works). A DNS or connection failure means the custom
domain is not set up yet.

### 4. Realtime (WebSockets)

The Worker forwards `Upgrade: websocket` requests. With
`SUPABASE_URL=https://api.yourdomain.com` in the Flutter app, Realtime uses
`wss://api.yourdomain.com/realtime/v1/...` automatically.

---

## Option A — Official Supabase Custom Domain (paid add-on)

Use only if you want a branded API URL **and** the network blocks the
`supabase.co` **name** but not Supabase IPs. Requires a paid Supabase plan.

1. Own a domain and pick a **subdomain** (required): `api.yourdomain.com`
   (root domains like `yourdomain.com` are not supported).
2. Create a DNS **CNAME**: `api` → `YOUR_PROJECT_REF.supabase.co` (low TTL).
3. Register the hostname with Supabase (Dashboard **Project Settings** →
   **General** → Custom Domains, or CLI). Current CLI flag is `--remote`:

   ```bash
   supabase login
   supabase domains create --remote=YOUR_PROJECT_REF --custom-hostname api.yourdomain.com
   ```

4. Add the ACME **TXT** record the command returns (e.g.
   `_acme-challenge.api.yourdomain.com`).
5. Verify (may need several attempts while DNS propagates; SSL can take up to
   ~30 minutes):

   ```bash
   supabase domains reverify --remote=YOUR_PROJECT_REF
   ```

6. Activate after OAuth/SAML prep if you use those providers:

   ```bash
   supabase domains activate --remote=YOUR_PROJECT_REF
   ```

7. Set the Flutter app URL to `https://api.yourdomain.com` (see below).

Official docs: https://supabase.com/docs/guides/platform/custom-domains

> If requests still fail without a VPN after activation, the ISP is likely
> blocking Supabase IPs. Switch to Option B.

---

## Configure the Flutter app

1. Copy the example env file if needed:

   ```powershell
   Copy-Item config\supabase.env.example.json config\supabase.env.json
   ```

2. Set **`SUPABASE_URL` to the proxy / custom domain**. Keep the same
   publishable (anon) key from the Supabase dashboard:

   ```json
   {
     "SUPABASE_URL": "https://api.yourdomain.com",
     "SUPABASE_PUBLISHABLE_KEY": "YOUR_SUPABASE_PUBLISHABLE_KEY"
   }
   ```

3. Rebuild (dart-defines are compile-time):

   ```powershell
   flutter run --dart-define-from-file=config/supabase.env.json
   ```

Do **not** ship production builds for Myanmar with
`https://xxxxx.supabase.co` as `SUPABASE_URL`.

### Auth redirect URLs

Email/password (current Home app) needs no Auth URL changes.

If you later add OAuth or magic links, add the custom-host callback in Supabase
Auth URL config, for example
`https://api.yourdomain.com/auth/v1/callback`, alongside the default
`*.supabase.co` callback while both hosts remain in use.

### Session persistence

The app stores the auth session in SharedPreferences under a stable key
(`sb-home-auth-token`), so switching from `*.supabase.co` to your proxy URL
does not force every user to sign in again after one rebuild.

---

## Why not only a VPN?

A VPN works around the ISP block but is poor UX for household users. A proxy
on a non-blocked host is the durable fix. The app’s HTTP timeouts, retries, and
offline-first Drift storage keep local use working when the network is still
slow or sync is temporarily down.
