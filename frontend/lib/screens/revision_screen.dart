import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api_client.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Révision du jour : cartes dues (pkg_revision.cartes_du_jour), notées avec SM-2.
class RevisionScreen extends ConsumerStatefulWidget {
  const RevisionScreen({super.key});

  @override
  ConsumerState<RevisionScreen> createState() => _RevisionScreenState();
}

class _RevisionScreenState extends ConsumerState<RevisionScreen> {
  List<Carte>? _session; // cartes figées au début de la session
  int _index = 0;
  bool _verso = false;
  bool _envoi = false;
  int _revues = 0;

  static const _boutons = [
    ('encore', 'Encore', 1, Couleurs.erreur),
    ('difficile', 'Difficile', 3, Couleurs.alerte),
    ('bien', 'Bien', 4, Couleurs.primaire),
    ('facile', 'Facile', 5, Couleurs.succes),
  ];

  Future<void> _noter(Carte carte, int qualite) async {
    final messager = ScaffoldMessenger.of(context);
    setState(() => _envoi = true);
    try {
      await ref.read(apiProvider).noterCarte(carte.id, qualite); // pkg_revision.maj_carte_sm2
      if (!context.mounted) return;
      setState(() {
        _index++;
        _revues++;
        _verso = false;
      });
      ref.invalidate(tableauBordProvider);
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  void _recharger() {
    setState(() {
      _session = null;
      _index = 0;
      _revues = 0;
      _verso = false;
    });
    ref.invalidate(cartesDuJourProvider);
  }

  @override
  Widget build(BuildContext context) {
    final cartes = ref.watch(cartesDuJourProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const EnTete(titre: 'Révision du jour', sousTitre: 'Algorithme SM-2 : plus une carte est facile, plus elle revient tard.'),
      AsyncVue<List<Carte>>(
        valeur: cartes,
        onReessayer: _recharger,
        chargement: const Center(child: Squelette(hauteur: 320, largeur: 640, rayon: 16)),
        donnees: (liste) {
          _session ??= liste;
          final session = _session!;
          if (session.isEmpty || _index >= session.length) {
            return SectionCard(
              child: EmptyState(
                icone: Icons.celebration_outlined,
                titre: session.isEmpty ? 'Rien à réviser aujourd\'hui' : 'Session terminée !',
                message: session.isEmpty
                    ? 'Passe un QCM : chaque erreur crée une carte à revoir.'
                    : '$_revues carte(s) revue(s). Les prochaines dates ont été calculées par SM-2.',
                action: Wrap(spacing: 8, children: [
                  OutlinedButton(onPressed: _recharger, child: const Text('Actualiser')),
                  FilledButton(onPressed: () => context.go('/qcm'), child: const Text('Passer un QCM')),
                ]),
              ),
            );
          }
          final carte = session[_index];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Row(children: [
                  Text('Carte ${_index + 1} sur ${session.length}', style: Polices.secondaire()),
                  const Spacer(),
                  Text('$_revues revue(s)', style: Polices.secondaire()),
                ]),
                const SizedBox(height: 8),
                BarreProgression(valeur: _index / session.length),
                const SizedBox(height: 20),
                GestureDetector(
                  onTap: () => setState(() => _verso = !_verso),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _Face(key: ValueKey('${carte.id}-$_verso'), carte: carte, verso: _verso),
                  ),
                ),
                const SizedBox(height: 20),
                if (!_verso)
                  FilledButton.icon(
                    onPressed: () => setState(() => _verso = true),
                    icon: const Icon(Icons.flip, size: 18),
                    label: const Text('Afficher la réponse'),
                  )
                else
                  Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    for (final (cle, libelle, qualite, couleur) in _boutons)
                      SizedBox(
                        width: 150,
                        child: OutlinedButton(
                          onPressed: _envoi ? null : () => _noter(carte, qualite),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: couleur,
                            side: BorderSide(color: couleur.withValues(alpha: 0.5)),
                            minimumSize: const Size(150, 56),
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(libelle, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(_duree(carte.intervalles[cle]), style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                      ),
                  ]),
              ]),
            ),
          );
        },
      ),
    ]);
  }

  static String _duree(int? jours) {
    if (jours == null) return '';
    if (jours <= 1) return '$jours jour';
    if (jours < 31) return '$jours jours';
    return '${(jours / 30).round()} mois';
  }
}

class _Face extends StatelessWidget {
  const _Face({super.key, required this.carte, required this.verso});
  final Carte carte;
  final bool verso;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 280),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: verso ? Couleurs.primaireClair : Couleurs.surface,
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        border: Border.all(color: verso ? Couleurs.primaire.withValues(alpha: 0.3) : Couleurs.bordure),
        boxShadow: ombreLegere,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StatusBadge('MATIERE', libelle: carte.matiere),
          const SizedBox(width: 8),
          if (carte.retard > 0) StatusBadge('A_REVOIR', libelle: 'en retard de ${carte.retard} j'),
          const Spacer(),
          Text(verso ? 'VERSO' : 'RECTO', style: Polices.secondaire(taille: 11).copyWith(letterSpacing: 1)),
        ]),
        const SizedBox(height: 28),
        if (!verso) ...[
          Text(carte.enonce, style: Polices.titre(20, poids: FontWeight.w600)),
          const SizedBox(height: 20),
          Text('Clique sur la carte pour voir la réponse', style: Polices.secondaire()),
        ] else ...[
          Text('Réponse', style: Polices.secondaire()),
          const SizedBox(height: 6),
          Text(carte.bonneReponse, style: Polices.titre(20, couleur: Couleurs.primaire)),
          if (carte.explication != null) ...[
            const SizedBox(height: 16),
            Text(carte.explication!, style: const TextStyle(fontSize: 14, height: 1.5)),
          ],
          const SizedBox(height: 16),
          Text('${carte.document}${carte.page != null ? ' · p. ${carte.page}' : ''}', style: Polices.secondaire(taille: 12)),
        ],
      ]),
    );
  }
}
