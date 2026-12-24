import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Connexion ou inscription (mot de passe haché en bcrypt côté API).
class ConnexionScreen extends ConsumerStatefulWidget {
  const ConnexionScreen({super.key});

  @override
  ConsumerState<ConnexionScreen> createState() => _ConnexionScreenState();
}

class _ConnexionScreenState extends ConsumerState<ConnexionScreen> {
  final _nom = TextEditingController();
  final _email = TextEditingController(text: 'amine@revisia.tn');
  final _motDePasse = TextEditingController();
  bool _inscription = false;
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    _nom.dispose();
    _email.dispose();
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final api = ref.read(apiProvider);
      final (jeton, utilisateur) = _inscription
          ? await api.inscription(_nom.text, _email.text, _motDePasse.text)
          : await api.connexion(_email.text, _motDePasse.text);
      if (!context.mounted) return;
      // données de l'utilisateur précédent éventuel, invalidées avant que
      // la session ne déclenche la redirection (l'écran est alors démonté)
      rafraichirApprentissage(ref);
      await ref.read(sessionProvider.notifier).ouvrir(jeton, utilisateur);
    } catch (e) {
      if (!context.mounted) return;
      setState(() => _erreur = messageErreur(e));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Couleurs.primaire, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.auto_awesome, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Text('RevisIA', style: Polices.titre(26)),
              ]),
              const SizedBox(height: 8),
              Text('Fiches, QCM et révision espacée à partir de tes cours',
                  style: Polices.secondaire(taille: 14), textAlign: TextAlign.center),
              const SizedBox(height: 28),
              SectionCard(
                titre: _inscription ? 'Créer un compte' : 'Connexion',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_inscription) ...[
                    TextField(controller: _nom, decoration: const InputDecoration(labelText: 'Nom complet')),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'E-mail'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _motDePasse,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Mot de passe'),
                    onSubmitted: (_) => _valider(),
                  ),
                  if (_erreur != null) ...[
                    const SizedBox(height: 12),
                    Text(_erreur!, style: const TextStyle(color: Couleurs.erreur, fontSize: 13)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _envoi ? null : _valider,
                    child: _envoi
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_inscription ? "S'inscrire" : 'Se connecter'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => setState(() => _inscription = !_inscription),
                    child: Text(_inscription ? "J'ai déjà un compte" : 'Créer un compte étudiant'),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Text('Comptes de test : amine@revisia.tn, sarra@revisia.tn, admin@revisia.tn\nMot de passe : Revisia2026',
                  style: Polices.secondaire(taille: 12), textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
  }
}
