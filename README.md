# Home

Shared household finance app built with Flutter. Data is stored locally first and synced to Supabase in realtime across devices.

## Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel)
- A [Supabase](https://supabase.com/) project with email/password auth enabled

## Setup

### 1. Clone and install dependencies

```bash
git clone <your-repo-url>
cd flutter_pj
flutter pub get
```

### 2. Configure Supabase (required for sign-in and sync)

Do **not** commit your real Supabase credentials. They stay in a local file that is ignored by Git.

1. Copy the example config:

   ```bash
   cp config/supabase.env.example.json config/supabase.env.json
   ```

   On Windows (PowerShell):

   ```powershell
   Copy-Item config\supabase.env.example.json config\supabase.env.json
   ```

2. Open [Supabase Dashboard](https://supabase.com/dashboard) → your project → **Project Settings** → **API**.
3. Fill in `config/supabase.env.json`:

   | Key | Where to find it |
   | --- | --- |
   | `SUPABASE_URL` | Custom domain or Cloudflare Worker URL (e.g. `https://api.yourdomain.com`). Avoid `*.supabase.co` in Myanmar — that host is often blocked. |
   | `SUPABASE_PUBLISHABLE_KEY` | **Project API keys** → publishable / anon key |

4. **If `*.supabase.co` is blocked** (common on Myanmar ISPs): set up a reverse proxy or custom domain and point `SUPABASE_URL` at it. Step-by-step guide: [`docs/supabase-custom-domain.md`](docs/supabase-custom-domain.md). A ready-to-deploy Cloudflare Worker lives in [`infra/cloudflare-supabase-proxy/`](infra/cloudflare-supabase-proxy/).

### 3. Run the database migration

In the Supabase SQL editor, run every file in `supabase/migrations/` in filename order, including:

```
supabase/migrations/202701010001_household_owner_member_access.sql
```

Deploy the member-admin Edge Function:

```bash
supabase functions deploy household-member-admin
```

Also enable **Email** provider under **Authentication** → **Providers**.

### 4. Run the app

**VS Code / Cursor:** use the **Home** launch configuration (loads `config/supabase.env.json` automatically).

**Command line:**

```bash
flutter run --dart-define-from-file=config/supabase.env.json
```

**Release APK:**

```bash
flutter build apk --dart-define-from-file=config/supabase.env.json
```

Without `config/supabase.env.json`, the app starts in local-only mode and Supabase sign-in will not work.

## Troubleshooting

### `Failed host lookup` or sign-up/sign-in network errors

- Confirm the device or emulator has internet access.
- If you are in Myanmar (or another region that blocks Supabase), do **not** use `https://xxxxx.supabase.co`. Deploy the Cloudflare Worker in `infra/cloudflare-supabase-proxy/` (or an official custom domain) and set `SUPABASE_URL` to that host. Details: [`docs/supabase-custom-domain.md`](docs/supabase-custom-domain.md).
- Rebuild the app after changing config (`flutter run` or a new APK build). Dart defines are baked in at compile time.
- For release builds, ensure you pass `--dart-define-from-file=config/supabase.env.json` when building.
- The app uses HTTP timeouts and offline-first local storage; a failed sync should show a banner instead of a blank screen.

## Project structure

| Path | Purpose |
| --- | --- |
| `lib/core/` | Config, routing, theme, errors, shared widgets/utils |
| `lib/data/` | Drift DB, repositories, Supabase client, sync |
| `lib/domain/` | Pure finance calculation and formatting |
| `lib/features/` | Feature modules (`presentation/` + `providers/`) |
| `config/supabase.env.example.json` | Template for local Supabase config (safe to commit) |
| `config/supabase.env.json` | Your local secrets (**gitignored**) |
| `supabase/migrations/` | SQL schema + RLS policies for Supabase |
| `docs/project-flow.md` | App flow and architecture notes |

## Security notes for GitHub

- Never commit `config/supabase.env.json`, `.env` files, or API keys in source code.
- The Supabase **publishable** key is intended for client apps and is protected by Row Level Security (RLS), but still keep it out of the repository.
- Release builds require Supabase config; local-only mode is debug/profile only.
- Do not commit build artifacts such as `*.apk` or `*.aab`.
- Apply all files under `supabase/migrations/`, including RLS hardening migrations.
- Deploy `supabase/functions/household-member-admin` so household owners can create member logins. Never put the service role key in the Flutter app.
