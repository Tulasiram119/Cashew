/// Android Google Sign-In + Firebase Auth often need the **Web** OAuth client ID
/// even when [google-services.json] has an empty `oauth_client` array (Firebase quirk).
///
/// Set this to the value shown in Firebase Console:
/// **Authentication** → **Sign-in method** → **Google** → **Web client ID**
/// (looks like `123456789-xxxx.apps.googleusercontent.com`).
///
/// Or Google Cloud Console → **APIs & Services** → **Credentials** →
/// OAuth 2.0 Client IDs → type **Web application** → Client ID.
///
/// Leave empty to rely only on `google-services.json` (works when `oauth_client` is populated).
const String googleSignInAndroidServerClientId = '';
