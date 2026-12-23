import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/modeles.dart';

/// Utilisateur connecté et jeton JWT, conservés dans le navigateur.
class Session {
  const Session({this.jeton, this.utilisateur});
  final String? jeton;
  final Utilisateur? utilisateur;
  bool get connecte => jeton != null && utilisateur != null;
}

class SessionNotifier extends Notifier<Session> {
  static const _cle = 'revisia_session';

  @override
  Session build() => const Session();

  /// Relit la session enregistrée (au démarrage de l'application).
  Future<void> restaurer() async {
    final prefs = await SharedPreferences.getInstance();
    final valeurs = prefs.getStringList(_cle);
    if (valeurs != null && valeurs.length == 5) {
      state = Session(
        jeton: valeurs[0],
        utilisateur: Utilisateur(
          id: int.parse(valeurs[1]),
          nom: valeurs[2],
          email: valeurs[3],
          role: valeurs[4],
        ),
      );
    }
  }

  Future<void> ouvrir(String jeton, Utilisateur u) async {
    state = Session(jeton: jeton, utilisateur: u);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cle, [jeton, '${u.id}', u.nom, u.email, u.role]);
  }

  Future<void> fermer() async {
    state = const Session();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cle);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(SessionNotifier.new);
