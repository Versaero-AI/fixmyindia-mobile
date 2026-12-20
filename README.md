# FixMyIndia Mobile

Flutter client for the FixMyIndia civic reporting platform.

## Feature packs

- OTP sign-in and secure on-device session storage.
- Nearby and Following community feeds, comments and issue support votes.
- Dedicated map explorer plus a separate Map Ops workspace with GPS recentering, report/category search, independent map layers, zoom controls and report inspection.
- Camera-only issue evidence capture with a visible FixMyIndia GPS/time stamp.
- Automatic state/city detection, with a manual city switcher for browsing.
- Anonymous reporting, KYC submission and rejected-KYC appeal workflow.
- Member profiles with their public reports, profile editing, followers/following, follow/unfollow and direct-message entry.
- End-to-end encrypted text conversations, realtime WebSocket events, delivery/read acknowledgements and per-chat mute controls.
- Notification inbox, unread badge and mark-all-read action.
- Privacy controls, blocked-account management and sign-out.

Issue photos are captured in-app. The report flow does not offer gallery selection.

## Optional Firebase push notifications

Foreground realtime updates work over the authenticated WebSocket connection.
Native push notifications use Firebase Cloud Messaging and remain dormant until
Firebase project identifiers are supplied at build time. Configure these Dart
compilation defines (do not commit credentials):

```bash
--dart-define=FIREBASE_API_KEY=... \
--dart-define=FIREBASE_APP_ID=... \
--dart-define=FIREBASE_MESSAGING_SENDER_ID=... \
--dart-define=FIREBASE_PROJECT_ID=... \
--dart-define=FIREBASE_IOS_BUNDLE_ID=...
```

The backend also needs its Firebase Admin service-account JSON in the private
`FCM_SERVICE_ACCOUNT_JSON` environment variable. The app registers its device
and FCM token with the authenticated `/devices/*` endpoints. Without both the
mobile Firebase identifiers and backend service-account configuration, the
app continues to use realtime WebSockets and does not claim background push is
active.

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
- `GET /posts` and authenticated `GET /posts/following`
- `POST /storage/upload?visibility=public` (multipart field: `file`)
- `POST /posts`, `/comments/:postId` and `/votes/:postId`
- `/users/me`, `/users/kyc`, `/users/kyc/appeal` and `/users/keys/*`
- `/follow/*`, `/chat/*`, `/notifications/*`, `/devices/*`

Issue publishing requires a KYC-verified account. Public image uploads are
processed by the backend before publication. The mobile client never publishes
raw GPS metadata from the image itself.
