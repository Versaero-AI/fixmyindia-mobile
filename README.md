# FixMyIndia Mobile

Flutter client for the FixMyIndia civic reporting platform.

## Current MVP

- Mobile-number OTP sign-in using the backend auth endpoints.
- Community issue feed with pull-to-refresh.
- Issue reporting with gallery photo upload and device location.
- Anonymous reporting preference.
- Secure token storage on-device.
- Account sign-out and privacy/KYC guidance.

## Public backend connection

The production app accepts **HTTPS only**. A domain name is not required: the
VPS can use a publicly trusted TLS certificate whose subject alternative name
contains its public IP address.

Build/run with the exact IP covered by the certificate:

```bash
flutter run --dart-define=API_BASE_URL=https://160.250.205.83
```

For a release APK:

```bash
flutter build apk --release \
  --dart-define=API_BASE_URL=https://160.250.205.83
```

The app validates the API URL before making requests. It rejects HTTP,
non-HTTPS schemes, URLs containing embedded credentials, query parameters or
fragments. Android cleartext traffic is disabled, and iOS App Transport
Security remains enabled. Normal platform certificate-chain and IP-address
SAN validation is not bypassed.

Do not put production secrets or access tokens in Dart defines. The app stores
the session token using platform secure storage.

### Certificate lifecycle

Let's Encrypt issues IP-address certificates, but these are short-lived
(160 hours, just over six days). The VPS must automatically renew the
certificate and reload the TLS reverse proxy. Do not ship the release app
until renewal has been tested end-to-end.

The backend repository contains the Nginx ingress templates and setup guide:
`deploy/PUBLIC_HTTPS_IP_DEPLOYMENT.md`.

### Why certificate pinning is not enabled yet

Pinning a short-lived leaf certificate would break every installed app at
renewal. First establish automated renewal and a stable public-key rotation
procedure. Until then, the app uses the platform's normal trusted TLS
validation, with no custom certificate bypass.

## Build Android

Requirements: Flutter 3.50+, Android SDK 35+, and a supported JDK.

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release \
  --dart-define=API_BASE_URL=https://160.250.205.83
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Backend endpoints used

- `POST /auth/request-otp`
- `POST /auth/verify-otp`
- `GET /posts?sort=recent&limit=20&offset=0`
- `POST /storage/upload?visibility=public` (multipart field: `file`)
- `POST /posts`

Issue publishing requires a KYC-verified account. Public image uploads are
processed by the backend before publication. The mobile client never publishes
raw GPS metadata from the image itself.
