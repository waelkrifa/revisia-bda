import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../screens/base_donnees_screen.dart';
import '../screens/connexion_screen.dart';
import '../screens/document_screen.dart';
import '../screens/matieres_screen.dart';
import '../screens/parametres_screen.dart';
import '../screens/qcm_screen.dart';
import '../screens/revision_screen.dart';
import '../screens/tableau_bord_screen.dart';
import '../widgets/app_shell.dart';
import 'session.dart';

/// Notifie go_router quand la session change (connexion / déconnexion).
class _EcouteSession extends ChangeNotifier {
  _EcouteSession(Ref ref) {
    ref.listen(sessionProvider, (_, _) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: _EcouteSession(ref),
    redirect: (context, etat) {
      final connecte = ref.read(sessionProvider).connecte;
      final versConnexion = etat.matchedLocation == '/connexion';
      if (!connecte && !versConnexion) return '/connexion';
      if (connecte && versConnexion) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/connexion', builder: (_, _) => const ConnexionScreen()),
      ShellRoute(
        builder: (_, _, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const TableauBordScreen()),
          GoRoute(
            path: '/matieres',
            builder: (_, etat) => MatieresScreen(
              recherche: etat.uri.queryParameters['q'],
              ouvrirDepot: etat.uri.queryParameters['depot'] == '1',
            ),
          ),
          GoRoute(path: '/documents', builder: (_, _) => const DocumentScreen(documentId: null)),
          GoRoute(
            path: '/documents/:id',
            builder: (_, etat) => DocumentScreen(documentId: int.tryParse(etat.pathParameters['id'] ?? '')),
          ),
          GoRoute(path: '/qcm', builder: (_, _) => const QcmScreen(qcmId: null)),
          GoRoute(
            path: '/qcm/:id',
            builder: (_, etat) => QcmScreen(qcmId: int.tryParse(etat.pathParameters['id'] ?? '')),
          ),
          GoRoute(path: '/revision', builder: (_, _) => const RevisionScreen()),
          GoRoute(path: '/base', builder: (_, _) => const BaseDonneesScreen()),
          GoRoute(path: '/parametres', builder: (_, _) => const ParametresScreen()),
        ],
      ),
    ],
  );
});
