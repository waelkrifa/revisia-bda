import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'session.dart';

/// Client HTTP : ajoute le jeton JWT à chaque requête et ferme la session
/// si l'API répond 401 (jeton expiré).
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(
    baseUrl: apiUrl,
    // Sur le web, Dio compte dans connectTimeout l'attente de la réponse, et
    // pas seulement la connexion : à 10 s, les générations longues (fiche,
    // QCM, PDF) étaient annulées. Une API arrêtée est signalée aussitôt par
    // connectionError, sans attendre ce délai.
    connectTimeout: const Duration(seconds: 120),
    receiveTimeout: const Duration(seconds: 120),
  ));
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      final jeton = ref.read(sessionProvider).jeton;
      if (jeton != null) options.headers['Authorization'] = 'Bearer $jeton';
      handler.next(options);
    },
    onError: (erreur, handler) {
      final chemin = erreur.requestOptions.path;
      if (erreur.response?.statusCode == 401 && !chemin.startsWith('/auth/')) {
        ref.read(sessionProvider.notifier).fermer();
      }
      handler.next(erreur);
    },
  ));
  return dio;
});

/// Message lisible pour l'utilisateur : le « detail » renvoyé par l'API
/// (message métier des packages Oracle, ORA-200xx) ou une erreur réseau.
String messageErreur(Object erreur) {
  if (erreur is DioException) {
    final donnees = erreur.response?.data;
    if (donnees is Map && donnees['detail'] != null) {
      final detail = donnees['detail'];
      if (detail is List && detail.isNotEmpty && detail.first is Map) {
        return 'Donnée invalide : ${(detail.first as Map)['msg']}';
      }
      return detail.toString();
    }
    if (erreur.type == DioExceptionType.connectionError ||
        erreur.type == DioExceptionType.connectionTimeout) {
      return "Impossible de joindre l'API ($apiUrl). Est-elle lancée ?";
    }
    return 'Erreur ${erreur.response?.statusCode ?? ''} : ${erreur.message ?? 'inconnue'}';
  }
  return erreur.toString();
}
