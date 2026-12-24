import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/session.dart';
import '../core/theme.dart';
import '../services/api.dart';
import 'communs.dart';

class _Entree {
  const _Entree(this.libelle, this.icone, this.chemin);
  final String libelle;
  final IconData icone;
  final String chemin;
}

const _apprendre = [
  _Entree('Tableau de bord', Icons.space_dashboard_outlined, '/'),
  _Entree('Matières', Icons.folder_copy_outlined, '/matieres'),
  _Entree('Document ouvert', Icons.description_outlined, '/documents'),
  _Entree('QCM', Icons.quiz_outlined, '/qcm'),
  _Entree('Révision du jour', Icons.style_outlined, '/revision'),
];

const _gestion = [
  _Entree('Base de données', Icons.storage_outlined, '/base'),
  _Entree('Paramètres', Icons.settings_outlined, '/parametres'),
];

/// Mise en page commune : barre latérale (ou tiroir sous 900 px) et barre du haut.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final large = MediaQuery.sizeOf(context).width >= Mesures.pointDeRupture;
    final barre = _BarreLaterale(fermerApres: !large);
    return Scaffold(
      drawer: large ? null : Drawer(width: Mesures.largeurBarreLaterale, child: barre),
      body: Row(children: [
        if (large) SizedBox(width: Mesures.largeurBarreLaterale, child: barre),
        if (large) const VerticalDivider(width: 1),
        Expanded(
          child: Column(children: [
            _BarreHaut(avecMenu: !large),
            const _BandeauDemo(),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(margeContenu(context)),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280), child: child),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _BarreLaterale extends ConsumerWidget {
  const _BarreLaterale({required this.fermerApres});
  final bool fermerApres;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chemin = GoRouterState.of(context).uri.path;
    final dues = ref.watch(tableauBordProvider).whenOrNull(data: (t) => t.cartesDues);
    final dernierDoc = ref.watch(dernierDocumentProvider);

    Widget entree(_Entree e) {
      final actif = e.chemin == '/' ? chemin == '/' : chemin.startsWith(e.chemin);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Material(
          color: actif ? Couleurs.primaireClair : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              if (fermerApres) Navigator.of(context).pop();
              if (e.chemin == '/documents') {
                context.go(dernierDoc == null ? '/documents' : '/documents/$dernierDoc');
              } else {
                context.go(e.chemin);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Icon(e.icone, size: 20, color: actif ? Couleurs.primaire : Couleurs.texteSecondaire),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(e.libelle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: actif ? FontWeight.w600 : FontWeight.w500,
                        color: actif ? Couleurs.primaire : Couleurs.texte,
                      )),
                ),
                if (e.chemin == '/revision' && (dues ?? 0) > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: Couleurs.primaire, borderRadius: BorderRadius.circular(99)),
                    child: Text('$dues',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          ),
        ),
      );
    }

    Widget groupe(String titre) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Text(titre.toUpperCase(),
              style: Polices.secondaire(taille: 11).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.8)),
        );

    return Container(
      color: Couleurs.surface,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 6),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: Couleurs.primaire, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Text('RevisIA', style: Polices.titre(19)),
          ]),
        ),
        groupe('Apprendre'),
        for (final e in _apprendre) entree(e),
        groupe('Gestion'),
        for (final e in _gestion) entree(e),
        const Spacer(),
        const _EncartOracle(),
      ]),
    );
  }
}

class _EncartOracle extends ConsumerWidget {
  const _EncartOracle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sante = ref.watch(santeProvider);
    final ok = sante.hasValue && sante.value?['statut'] == 'ok';
    final version = sante.value?['base']?['version'] ?? '';
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Couleurs.fond,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Couleurs.bordure),
      ),
      child: Row(children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: sante.isLoading ? Couleurs.alerte : (ok ? Couleurs.succes : Couleurs.erreur),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(sante.isLoading ? 'Connexion…' : (ok ? 'Oracle connecté' : 'Oracle injoignable'),
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text(ok ? '23ai Free · FREEPDB1 · $version' : 'Vérifier docker compose',
                style: Polices.secondaire(taille: 11), overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

class _BarreHaut extends ConsumerStatefulWidget {
  const _BarreHaut({required this.avecMenu});
  final bool avecMenu;

  @override
  ConsumerState<_BarreHaut> createState() => _BarreHautState();
}

class _BarreHautState extends ConsumerState<_BarreHaut> {
  final _recherche = TextEditingController();

  @override
  void dispose() {
    _recherche.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final utilisateur = ref.watch(sessionProvider).utilisateur;
    final dues = ref.watch(tableauBordProvider).whenOrNull(data: (t) => t.cartesDues) ?? 0;
    final etroit = MediaQuery.sizeOf(context).width < 600;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: Couleurs.surface,
        border: Border(bottom: BorderSide(color: Couleurs.bordure)),
      ),
      child: Row(children: [
        if (widget.avecMenu)
          IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer()),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TextField(
                controller: _recherche,
                decoration: const InputDecoration(
                  hintText: 'Rechercher une matière ou un document…',
                  prefixIcon: Icon(Icons.search, size: 20),
                  fillColor: Couleurs.fond,
                ),
                onSubmitted: (q) => context.go(Uri(path: '/matieres', queryParameters: {'q': q}).toString()),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          tooltip: 'Notifications',
          onPressed: () => afficherMessage(context,
              dues > 0 ? '$dues carte(s) à réviser aujourd\'hui' : 'Aucune carte due aujourd\'hui'),
          icon: Badge(
            isLabelVisible: dues > 0,
            label: Text('$dues'),
            child: const Icon(Icons.notifications_none),
          ),
        ),
        const SizedBox(width: 8),
        if (!etroit)
          FilledButton.icon(
            onPressed: () => context.go('/matieres?depot=1'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nouveau document'),
          ),
        const SizedBox(width: 12),
        PopupMenuButton<String>(
          tooltip: utilisateur?.email ?? '',
          onSelected: (v) async {
            if (v == 'deconnexion') {
              final routeur = GoRouter.of(context);
              await ref.read(sessionProvider.notifier).fermer();
              if (!context.mounted) return;
              routeur.go('/connexion');
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(enabled: false, child: Text('${utilisateur?.nom ?? ''} · ${utilisateur?.role ?? ''}')),
            const PopupMenuItem(value: 'deconnexion', child: Text('Se déconnecter')),
          ],
          child: CircleAvatar(
            radius: 18,
            backgroundColor: Couleurs.primaireClair,
            child: Text(utilisateur?.initiales ?? '?',
                style: const TextStyle(color: Couleurs.primaire, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ),
      ]),
    );
  }
}

/// Bandeau affiché quand LLM_API_KEY est vide côté backend.
class _BandeauDemo extends ConsumerWidget {
  const _BandeauDemo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(configProvider).whenOrNull(data: (c) => c['mode_demo'] == true) ?? false;
    if (!demo) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: Couleurs.alerteClair,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: const Row(children: [
        Icon(Icons.science_outlined, size: 18, color: Couleurs.alerte),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'Mode démo : IA factice. Fiches, QCM et explications sont construits à partir des passages, '
            'sans modèle de langage (LLM_API_KEY vide).',
            style: TextStyle(color: Couleurs.alerte, fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ]),
    );
  }
}
