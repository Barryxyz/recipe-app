# Spoil Not

(The code, Xcode project and bundle id still use the working name "Fridge".)

An iOS app that tracks what's in your fridge (by photo or manual entry) and generates recipes from it. See [DESIGN.md](DESIGN.md) and the per-feature [specs](specs/README.md).

## Layout

```
ios/        SwiftUI app. project.yml is the source of truth; the .xcodeproj is generated.
supabase/   Supabase config, migrations, seed data and Edge Functions
specs/      Feature specs
scripts/    Repo tooling
```

## Setup

### Tools
- **Xcode 16+**, with the iOS platform installed (Xcode → Settings → Components, or `xcodebuild -downloadPlatform iOS`).
- Point the command-line tools at Xcode: `sudo xcode-select -s /Applications/Xcode.app`
- **Deno** (type-checks the Edge Functions in `scripts/test.sh`): `brew install deno`, or the binary from its GitHub releases.
- **XcodeGen** and the **Supabase CLI**: `brew install xcodegen supabase/tap/supabase`, or download the binaries from their GitHub releases.

### Supabase (hosted, free tier)
The prototype uses one hosted project for both Dev and Prod. Docker / `supabase start` isn't needed yet.

1. Create a project at [supabase.com](https://supabase.com).
2. Link this repo to it: `supabase link --project-ref <project-ref>`
3. Set the Anthropic key as a function secret. It is never committed and never sent to the app:
   `supabase secrets set ANTHROPIC_API_KEY=sk-ant-...`
4. Deploy the functions: `supabase functions deploy`
   Prototype secret: `supabase secrets set REQUIRE_PURCHASE=false` (AI functions otherwise require a verified purchase, F0.6).
   Optional: `SCAN_MODEL`, `RECIPE_MODEL`, `FALLBACK_MODEL`, `*_EFFORT`, and `AI_ENABLED=false` as the emergency stop. See `supabase/functions/_shared/config.ts`.
5. Apply migrations: `supabase db push --remote`
6. In the dashboard, Settings → Data API → **Exposed schemas**: add `app` and `catalog`.
7. Load the ingredient catalog (safe to rerun): `supabase db query --remote -f supabase/seed/load_catalog.sql`
   To change items, edit `supabase/seed/catalog_items.csv` and rebuild with `python3 -I supabase/seed/build_catalog_seed.py <unzipped USDA SR Legacy CSV folder>` (see the script header).
8. Run the row-level security test (rolled back, leaves no data): `supabase db query --remote -f supabase/tests/rls_test.sql`. It prints `PASS` or the failed checks.

### iOS app
1. Put the project URL and **publishable** key (Project Settings → API Keys) in `ios/Config/Dev.xcconfig` and `ios/Config/Prod.xcconfig`. Both are public by design. Never put a secret key there: this repo is public.
2. Generate the Xcode project: `cd ios && xcodegen`
3. Plug in your iPhone (Developer Mode on, unlocked) and run `./scripts/run-on-iphone.sh` from the Terminal app.
   Xcode's Run button doesn't work with Xcode 16.4 and an iOS 27 iPhone (it fails extracting debug symbols); the script installs without them.
   Signed with the paid team (V2KLBCFV26), the install lasts a year.

### TestFlight
Uploads need Xcode 26 or later, so they're built on GitHub's Mac runners:
`gh workflow run testflight.yml` (or Actions → TestFlight → Run workflow). The workflow runs
`scripts/upload-testflight.sh` with the App Store Connect API key from the repo secrets
(`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`; Admin role, needed for cloud signing). The build
number is a timestamp. Builds reach internal testers automatically after Apple processes them.

## Tests
```
./scripts/test.sh        # everything
./scripts/test.sh db     # database only (~10 s)
./scripts/test.sh ios    # iOS unit tests on the simulator
```
- `supabase/tests/*.sql`: row-level security, the sign-up trigger, catalog completeness and search. They run against the hosted project inside a rolled-back transaction, so they leave no data. Each prints `PASS` or the failed checks.
- `ios/FridgeTests/`: unit tests (XCTest). The first simulator run is slow because it compiles the Supabase SDK.

- `scripts/test-ai.sh`: AI function checks against the hosted project (auth, fallback, 413, model switch, kill switch). Makes real model calls (a fraction of a cent), so it isn't part of `test.sh`.

Each feature adds tests for its spec's acceptance criteria.

## Checking the key never ships
After a build, this should print nothing:
```
grep -r "sk-ant-" ~/Library/Developer/Xcode/DerivedData/Fridge-*/Build/Products/*/Fridge.app
```
