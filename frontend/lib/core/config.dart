/// Adresse de l'API FastAPI.
/// Modifiable au lancement : flutter run --dart-define=API_URL=http://...
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8000',
);
