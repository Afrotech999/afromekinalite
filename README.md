# Afromekina Lite

A lighter, faster Android app for the Afromekina car marketplace. It uses the
same API and the same accounts as the main Afromekina app.

Version in this repository: 0.6.0 (preview).

## What is in the app

- Home with quick picks (EV, Hybrid, SUV, BYD, Below 3M, Below 4M), featured cars and a rent shelf
- Car page with full screen photos, call and chat
- Search with budget, body type, brand, fuel, gearbox and year
- Cars for rent
- Saved cars, recently viewed, my listings, my profile
- Sign in (email and password, Telegram), sign up with email code, forgot password
- Post a car in 3 steps, with camera or gallery photos
- Chats with sellers

## Code

All code is in `lib/`:

- `main.dart` - home, car page, search, More, saved cars, profile, my listings, rent, top bar
- `api.dart` - read-only calls to the Afromekina API (cars, rentals, brands)
- `auth.dart` - sign in, sign up, signed-in API calls, posting a car
- `sell_chat.dart` - posting form, account screens, chats

## Build

Built with Flutter 3.50.3.

```
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64
```

## Good to know

- Application id: `com.afromekina.lite`
- API: `https://api.afromekina.com/api`
- The release build is signed with the Android debug key. A real signing key
  must be set up before the app can go to Play Store.
- Google Sign-In is not included on purpose.
- Sign up, posting, chats and my listings have not been tested on a phone with
  a real account yet.
- Not built yet: push notifications, crash reporting, automated tests, full
  Amharic translation, profile editing.
