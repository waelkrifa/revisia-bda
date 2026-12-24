import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router.dart';
import 'core/session.dart';
import 'core/theme.dart';

/// RevisIA – interface Flutter Web.
/// Lancement : flutter run -d chrome --web-port 5000
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // pas de nouvel essai automatique en cas d'erreur : l'écran affiche
  // l'erreur et un bouton « Réessayer »
  final conteneur = ProviderContainer(retry: (_, _) => null);
  await conteneur.read(sessionProvider.notifier).restaurer();
  runApp(UncontrolledProviderScope(container: conteneur, child: const RevisiaApp()));
}

class RevisiaApp extends ConsumerWidget {
  const RevisiaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'RevisIA',
      debugShowCheckedModeBanner: false,
      theme: themeClair(),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      // « delegates » (pluriel) = Material + Widgets + Cupertino : sans le
      // délégué Cupertino, la locale fr déclenche une exception au build
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
