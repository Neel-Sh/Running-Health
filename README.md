# Running Health / SharedStride

An experimental iOS fitness and partner-sharing app. The GitHub repository is named **Running-Health**, while its Xcode project and source folder retain the name **Just Us**.

## Source features

- HealthKit dashboards, running sessions, route maps, and workout planning.
- Nutrition, sleep, body-composition views, and coaching services.
- Firebase authentication, partner pairing, and shared fitness data.
- StoreKit subscription scaffolding and local product configuration.

## Open and configure

```sh
git clone https://github.com/Neel-Sh/Running-Health.git
cd Running-Health
open 'Just Us.xcodeproj'
```

Use Xcode with an iOS 18 or newer SDK; the deployment target is **iOS 18.0**. Select the **Just Us** scheme and your own signing team. Allow Xcode to resolve the Firebase Swift packages.

The app initializes Firebase at launch. Replace the existing client configuration with your own Firebase project's `GoogleService-Info.plist` and matching bundle identifier before connecting accounts. Configure that project's authentication and database access rules separately. Review [Firebase setup status](FIREBASE_SETUP.md) before attempting any deployment.

Use a physical iPhone for HealthKit, location, and running acceptance. Partner sharing requires separately configured accounts; StoreKit configuration does not prove live purchase availability.

## Project map

| Path | Purpose |
| --- | --- |
| `Just Us/Models/`, `Just Us/Services/` | Health, workout, coaching, and subscription logic |
| `Just Us/Views/` | Fitness and partner-facing screens |
| `Just Us/AuthViewModel.swift`, `Just Us/FitnessCoupleService.swift` | Authentication and partner sharing |
| `Just UsTests/`, `Just UsUITests/` | Xcode test targets |
| `Products.storekit` | Local StoreKit test configuration |

## Development status

This repository does not include a complete backend deployment or a verified end-to-end device setup. Health data, partner sharing, and any AI integrations need review with your own services before use. See [Contributing](CONTRIBUTING.md). No repository-wide license file is included.
