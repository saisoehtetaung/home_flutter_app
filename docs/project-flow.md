# Project Flow

## Current App Goal

**Home** is a shared household finance app with offline-first local storage and Supabase realtime sync across devices.

## Main User Flow

1. The user opens the app and signs in with Supabase email/password.
2. On sign-in, remote data is pulled into local SQLite and realtime listeners start. After reinstall the local database is empty, so this pull runs before any starter household is created.
3. The user gets a household automatically only if none exists locally or remotely for their user id, with default accounts and categories. If the restore pull fails, the app does not create a blank household.
4. The user records income, expense, or transfer transactions on a create screen that supports batch drafts: one shared transaction date, add multiple entries to a batch, then submit all at once.
5. The transactions screen shows the full list with filters. Create uses `/transactions/create`.
6. The user can edit transactions in open months. Closed months stay read-only.
7. The shopping list screen confirms grocery trips as Grocery Shopping expenses. Items total appears under the Items heading, above the item list.
8. Local writes enqueue to `sync_queue_items`, upload to Supabase when online, and other devices receive updates through Supabase Realtime streams.
9. The dashboard shows realtime local totals for a selectable month (prev/next), with multi-select category filter chips on Category Totals.
10. The user selects a through month on the month close screen. All open months from the last close (or earliest transaction month) through that month are recalculated and closed in one step. Closed months become read-only and balances carry forward.
11. Navigation uses a push stack. Only the dashboard exits the app on back.

## Folder Structure

```
lib/
  main.dart
  core/                 # config, routing, theme, errors, shared widgets/utils
  data/
    local/              # Drift SQLite
    remote/             # Supabase client wrapper
    repositories/       # FinanceRepository (local-first use cases)
    sync/               # offline queue + realtime pull
  domain/               # pure finance math + formatters
  features/
    auth/               # presentation + providers
    session/            # active household bootstrap providers
    dashboard/
    transactions/
    accounts/
    categories/
    household/
    shopping/
    month_close/
    shared/widgets/
```

Feature screens live under `presentation/`. Feature-specific Riverpod state lives under `providers/`. Cross-feature session state (active household, accounts/categories streams) lives in `features/session`.

## Supabase Setup

- Copy `config/supabase.env.example.json` to `config/supabase.env.json` and fill in your API URL and publishable key. The local file is gitignored.
- Prefer a **custom domain or Cloudflare Worker proxy** URL for `SUPABASE_URL` when `*.supabase.co` is blocked (e.g. Myanmar). See `docs/supabase-custom-domain.md` and `infra/cloudflare-supabase-proxy/`.
- Pass `--dart-define-from-file=config/supabase.env.json` when running or building the app (the VS Code **Home** launch config does this).
- `lib/core/config/supabase_config.dart` keeps empty defaults only; credentials must come from the local env file or dart-defines.
- Client init uses a resilient HTTP client (timeouts + retries) and persists auth sessions in SharedPreferences under a stable key.
- Run the SQL migrations in `supabase/migrations/` on the Supabase project before first use (including RLS hardening migrations).
- Enable email/password auth in the Supabase dashboard.
- Release builds require Supabase config. Local-only mode is allowed in debug/profile only. Init/network failures surface an offline banner instead of hanging startup.

## Data Flow

```mermaid
flowchart LR
  UserAction[User Action] --> Repository[FinanceRepository]
  Repository --> LocalDb[Drift SQLite]
  Repository --> SyncQueue[Local Sync Queue]
  LocalDb --> UiStreams[Realtime UI Streams]
  SyncQueue --> SyncService[SyncService Upload]
  SyncService --> Supabase[Supabase Postgres]
  Supabase --> RemoteSync[RemoteSyncService Realtime]
  RemoteSync --> LocalDb
```

## Backend Privacy

Each household has one owner. The owner creates member Auth accounts through the `household-member-admin` Edge Function. Members sign in with those credentials.

Supabase uses household membership Row Level Security. Members can read household dashboard aggregates, accounts, and categories, but they can only read or change transactions they created. Owners can read and change every household transaction and are the only users who can close months or manage members. Insert policies still require `created_by = auth.uid()` so clients cannot spoof attribution. Closed months are protected by both local repository checks and Supabase policies.

## Offline Behavior

Local writes are stored immediately in Drift and queued in `sync_queue_items`. When the device is online, `SyncService` uploads queued JSON payloads in dependency order (households → members → accounts/categories → transactions → monthly rows). Bootstrap waits only for household membership foundation sync, then uploads the rest in the background so the UI is not stuck on a loading spinner. `RemoteSyncService` keeps household tables synced through Supabase Realtime.

If the device has local household data but no remote membership yet, bootstrap re-queues the local household tree so a previous failed upload can recover. Monthly balance/closure ids are deterministic UUIDs (not composite strings) because Supabase columns are `uuid`. Owner membership is required before dependent rows can pass RLS.

Active household resolution is scoped to the signed-in user (owner or membership), not “first household on device”. When several households exist for that user, the oldest one is used so a reinstall duplicate does not hide the original workspace. Uninstall removes the on-device SQLite file; signing in with the same account restores cloud data instead of starting a new database.

## Code Conventions

App-facing code, identifiers, UI strings, comments, and docs are written in English. Public Dart classes and functions include `///` documentation. UI errors use `userFacingErrorMessage` so raw provider/SQL messages are not shown to users.
