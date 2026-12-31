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
- Sign-in is real: `AppleSignInService` shows the Apple ID sheet, exchanges the identity token at `openhealth-server` (`POST /api/account/apple/sign-in/`) and keeps the API token in the Keychain. The server URL is the `OPENHEALTH_SERVER_URL` build setting in `project.yml` (the Railway production server). Debug builds launched with `-mockSignIn` use `MockSignInService` instead; UI tests pass it. Making widgets and Health are still mocks.
- Everything in `OpenHealth/Debug/` is wrapped in `#if DEBUG` and must stay out of release builds.
- Every screen and state has a `#Preview`. Light appearance only for now.
- Copy wording from the design exactly. The app name is Open Health.

## Screenshots
Debug builds accept `-debugScene <picture name>` (see `DebugScene` in `OpenHealth/Debug/DebugMenu.swift`) to open a screen as it appears in `open-health-design/screens/`. Add `-AppleLocale en_US` so dates match the pictures.
