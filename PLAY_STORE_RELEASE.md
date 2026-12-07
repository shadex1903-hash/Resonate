# ALPHA release and backend deployment

## Android release signing

The Android application ID is `com.alpha.app`. The Play Console upload must use the same application ID and an upload key that matches the Play Console app.

Repository Actions secrets required by `.github/workflows/build_and_deploy.yml`:

- `ANDROID_KEYSTORE`: base64-encoded upload keystore
- `ANDROID_KEY_PROPERTIES`: base64-encoded Java properties file. `storeFile` must be relative to `android/app`, normally `../upload-keystore.jks`.
- `ANDROID_RELEASE_SERVICE_ACCOUNT`: base64-encoded Google Play Developer API service-account JSON
- Existing Appwrite build secrets used by the current release workflow: `APPWRITE_PROJECT_ID`, `APPWRITE_BASE_DOMAIN`, and `APPWRITE_MQTT_HOST`.

Run the workflow manually on branch `alpha/firebase-foundation` only after confirming those secrets and the Play Console app are configured. The workflow uploads the bundle to the Play Console `qa` track. It does not automatically publish to production.

## Firebase backend deployment

Run `.github/workflows/firebase-deploy.yml` manually after adding the repository secret `FIREBASE_SERVICE_ACCOUNT_ALPHA_86532` with a Firebase service-account JSON authorized for project `alpha-86532`.

Before deploying, configure these Firebase Functions secrets in project `alpha-86532`:

- `LIVEKIT_URL`
- `LIVEKIT_API_KEY`
- `LIVEKIT_API_SECRET`

The room callables, including `createLiveKitRoom`, `joinLiveKitRoom`, and `ensureAlphaRooms`, require those LiveKit secrets. The callable source being present in GitHub does not mean it is deployed to Firebase.

The app's Firebase Storage bucket is configured as `gs://alpha-86532.firebasestorage.app`. Confirm that this bucket exists and that Firebase Storage is enabled for the project before testing video and story uploads.

## Release gate

A successful CI build and a QA-signed APK/AAB are not the same as a Play Store-ready release. A production release also requires the configured upload keystore, Play Console service account, Firebase deployment, LiveKit credentials, Storage bucket, Play Console app setup, privacy policy, data-safety declarations, content rating, screenshots, and review approval.
