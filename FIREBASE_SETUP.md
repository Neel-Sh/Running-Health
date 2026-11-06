# Firebase setup status

The iOS app imports Firebase and initializes it at launch. Its client configuration is in `Just Us/GoogleService-Info.plist`.

## Use your own backend

1. Create your own Firebase project and register an iOS app matching your chosen bundle identifier.
2. Supply that app's client configuration at the path above and select your own signing team in Xcode.
3. Review the authentication and Firestore calls in `Just Us/AuthViewModel.swift` and `Just Us/FitnessCoupleService.swift`, then configure the required services and access rules in your project.
4. Test sign-in, partner pairing, authorization, and deletion with test accounts before storing real data.

## Missing deployment assets

`firebase.json` references a root `functions/` directory, `firestore.rules`, and `firestore.indexes.json`, but these deployment assets are absent from the public repository. The earlier setup document described a deployed `sendMomentNotification` function without including its implementation. There is no reproducible backend deployment in this checkout.

Do not run `firebase deploy` against the checked-in `.firebaserc` project alias as a setup step. Restore and review the function source, add rules and configuration for your own project, and verify notifications on devices before claiming push support.
