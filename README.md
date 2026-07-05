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
   | `SUPABASE_URL` | **Project URL** (e.g. `https://xxxxx.supabase.co`) |
   | `SUPABASE_PUBLISHABLE_KEY` | **Project API keys** → publishable / anon key |

### 3. Run the database migration

In the Supabase SQL editor, run the migration file:

```
supabase/migrations/202607050001_initial_finance_schema.sql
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
- Check `SUPABASE_URL` in `config/supabase.env.json` matches your Supabase project URL exactly.
- Rebuild the app after changing config (`flutter run` or a new APK build). Dart defines are baked in at compile time.
- For release builds, ensure you pass `--dart-define-from-file=config/supabase.env.json` when building.

## Project structure

| Path | Purpose |
| --- | --- |
| `lib/` | Flutter app code |
| `config/supabase.env.example.json` | Template for local Supabase config (safe to commit) |
| `config/supabase.env.json` | Your local secrets (**gitignored**) |
| `supabase/migrations/` | SQL schema for Supabase |
| `docs/project-flow.md` | App flow and architecture notes |

## Security notes for GitHub

- Never commit `config/supabase.env.json`, `.env` files, or API keys in source code.
- The Supabase **publishable** key is intended for client apps and is protected by Row Level Security (RLS), but still keep it out of the repository.
- Do not commit build artifacts such as `*.apk` or `*.aab`.
