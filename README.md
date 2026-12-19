# FixMyIndia Mobile

Flutter client for the FixMyIndia civic reporting platform.

## Current MVP

- Mobile-number OTP sign-in using the backend auth endpoints.
- Community issue feed with pull-to-refresh.
- Issue reporting with gallery photo upload and device location.
- Anonymous reporting preference.
- Secure token storage on-device.
- Account sign-out and privacy/KYC guidance.

## Backend connection

The API endpoint is intentionally supplied at build/run time. Use an HTTPS API hostname:

```bash
flutter run --dart-define=API_BASE_URL=https://api.example.com
```

Do not put production secrets or tokens in Dart defines. The app stores the session token using platform secure storage.

## Build Android

Requirements: Flutter 3.50+, Android SDK 36, and a supported JDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_BASE_URL=https://api.example.com
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Backend endpoints used

- `POST /auth/request-otp`
- `POST /auth/verify-otp`
- `GET /posts?sort=recent&limit=20&offset=0`
- `POST /storage/upload?visibility=public` (multipart field: `file`)
- `POST /posts`

Issue publishing requires a KYC-verified account. Public image uploads are processed by the backend before publication. The mobile client never publishes raw GPS metadata from the image itself.
