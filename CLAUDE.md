# Open Health (iOS)

SwiftUI app, iOS 18+, Swift 6 with strict concurrency. The design is in `open-health-design/` (pictures are the source of truth, HTML is a spec only).

## Project
- `project.yml` is the source for the Xcode project. After adding or removing files run `xcodegen generate` and commit the regenerated `OpenHealth.xcodeproj`.
- Build: `xcodebuild -project OpenHealth.xcodeproj -scheme OpenHealth -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build`
- Test: same with `test` (Swift Testing unit tests plus XCUITest flow tests). The build must have no warnings.

## Rules
- Colors, sizes and fonts live in `OpenHealth/Theme/Theme.swift`. Don't hard-code them in views.
- Fonts use iOS text styles so they grow with Dynamic Type. Card heights are minimums, never fixed.
- Views talk only to the protocols in `OpenHealth/Services/Services.swift` (`SignInService`, `WidgetMaker`, `HealthReader`). Mocks live in `OpenHealth/Mocks/`. The date is injected (`AppModel.today`), fixed to Sunday, December 27, 2026 in mock mode.
- Never show "not allowed" for Health: HealthKit doesn't tell apps that reading was refused. Show "No data yet".
- Sign-in is real: `AppleSignInService` shows the Apple ID sheet, exchanges the identity token at `openhealth-server` (`POST /api/account/apple/sign-in/`) and keeps the API token in the Keychain. The server URL is the `OPENHEALTH_SERVER_URL` build setting in `project.yml` (the Railway production server). Debug builds launched with `-mockSignIn` use `MockSignInService` instead; UI tests pass it. Making widgets and the widgets' Health reads are still mocks.
- Everything in `OpenHealth/Debug/` is wrapped in `#if DEBUG` and must stay out of release builds.
- Every screen and state has a `#Preview`. Light appearance only for now.
- Copy wording from the design exactly. The app name is Open Health.

## Health database
- `OpenHealth/HealthStore/` copies HealthKit (read-only) into SQLite with GRDB. The schema is `docs/database/schema.sql`; `HealthDatabase.schemaV1` is its "v1" migration. Never edit a shipped migration: add a new one.
- Health data never leaves the device: the database folder is excluded from backup and uses complete file protection. Never log health values (only type names, counts and errors).
- The `sample_type` rows are seeded by the migration (sleep, HRV, resting heart rate). To sync another type, insert its row in a new migration and add it to `HealthTypeRegistry.synced`; a type without a row fails with `unknownType`.
- Sync talks to HealthKit only through `HealthSampleSource`; tests use `FakeHealthSource`. In live builds it runs every time the app comes to the front. The debug menu's "Sync Health data" asks for access and syncs.

## Screenshots
Debug builds accept `-debugScene <picture name>` (see `DebugScene` in `OpenHealth/Debug/DebugMenu.swift`) to open a screen as it appears in `open-health-design/screens/`. Add `-AppleLocale en_US` so dates match the pictures.
