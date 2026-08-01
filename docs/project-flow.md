# Project Flow

## Current App Goal

**Home** is a shared household finance app with offline-first local storage and Supabase realtime sync across devices.

## Main User Flow

1. The user opens the app and signs in with Supabase email/password.
2. On sign-in, remote data is pulled into local SQLite and realtime listeners start.
3. The user gets a household automatically if none exists, with default accounts and categories.
4. The user records income, expense, or transfer transactions on a create screen that supports batch drafts: one shared transaction date, add multiple entries to a batch, then submit all at once.
5. The transactions screen shows the full list with filters. Create uses `/transactions/create`.
6. The user can edit transactions in open months. Closed months stay read-only.
7. The shopping list screen confirms grocery trips as Grocery Shopping expenses. Items total appears under the Items heading, above the item list.
8. Local writes enqueue to `sync_queue_items`, upload to Supabase when online, and other devices receive updates through Supabase Realtime streams.
9. The dashboard shows realtime local totals for a selectable month (prev/next), with multi-select category filter chips on Category Totals.
10. The user selects a through month on the month close screen. All open months from the last close (or earliest transaction month) through that month are recalculated and closed in one step. Closed months become read-only and balances carry forward.
11. Navigation uses a push stack. Only the dashboard exits the app on back.

## Supabase Setup

- Copy `config/supabase.env.example.json` to `config/supabase.env.json` and fill in your project URL and publishable key. The local file is gitignored.
- Pass `--dart-define-from-file=config/supabase.env.json` when running or building the app (the VS Code **Home** launch config does this).
- `lib/config/supabase_config.dart` keeps empty defaults only; credentials must come from the local env file or dart-defines.
- Run the SQL migration in `supabase/migrations/202607050001_initial_finance_schema.sql` on the Supabase project before first use.
- Enable email/password auth in the Supabase dashboard.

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

Supabase uses household membership Row Level Security. A user can only read or write rows for households where they are a member. Closed months are protected by both local repository checks and Supabase policies.

## Offline Behavior

Local writes are stored immediately in Drift and queued in `sync_queue_items`. When the device is online, `SyncService` uploads queued JSON payloads in dependency order (households → members → accounts/categories → transactions → monthly rows). Bootstrap waits only for household membership foundation sync, then uploads the rest in the background so the UI is not stuck on a loading spinner. `RemoteSyncService` keeps household tables synced through Supabase Realtime.

If the device has local household data but no remote membership yet, bootstrap re-queues the local household tree so a previous failed upload can recover. Monthly balance/closure ids are deterministic UUIDs (not composite strings) because Supabase columns are `uuid`. Owner membership is required before dependent rows can pass RLS.

## Code Conventions

App-facing code, identifiers, UI strings, comments, and docs are written in English. Public Dart classes and functions include `///` documentation.
