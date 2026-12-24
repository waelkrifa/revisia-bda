/// Adresse de l'API FastAPI, fixée à la compilation :
///   flutter run                                  -> http://localhost:8000 (développement)
///   flutter run --dart-define=API_URL=http://... -> adresse donnée
///   flutter build web --dart-define=API_URL=same-origin
///       -> même adresse que la page (Uri.base.origin) : l'application est
///          servie par FastAPI sur /app/ (scripts/partager.ps1, tunnel)
const String _apiUrlCompilee = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8000',
);

final String apiUrl = _apiUrlCompilee == 'same-origin' ? Uri.base.origin : _apiUrlCompilee;
