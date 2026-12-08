// Project keys. Paste yours from Supabase -> Project Settings -> API.
// The anon key is meant to ship inside apps (Row Level Security protects the data);
// the Claude key never goes here: it lives in the Supabase Edge Function's secrets.
// Both can also be passed at build time: --dart-define=SUPABASE_URL=... etc.
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://atacqfslqunycvfwqmey.supabase.co',
);
const supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_JdfOMbC5GUudKkA--OncEg_57CreveV',
);

/// Google Cloud "Web application" OAuth client id (Supabase -> Auth -> Google uses the same).
/// Empty hides the Google button.
const googleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue: '',
);

bool get supabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
