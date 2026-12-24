import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Écran « Base de données » : pkg_admin (USER_TABLES, USER_OBJECTS, JOURNAL_AUDIT).
class BaseDonneesScreen extends ConsumerStatefulWidget {
  const BaseDonneesScreen({super.key});

  @override
  ConsumerState<BaseDonneesScreen> createState() => _BaseDonneesScreenState();
}

class _BaseDonneesScreenState extends ConsumerState<BaseDonneesScreen> {
  int _onglet = 0;

  void _rafraichir() {
    ref.invalidate(resumeBaseProvider);
    ref.invalidate(tablesProvider);
    ref.invalidate(objetsProvider);
    ref.invalidate(journalProvider);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(
        titre: 'Base de données',
        sousTitre: 'Oracle 23ai Free · schéma REVISIA · le backend se connecte en REVISIA_APP (role_etudiant).',
        actions: [OutlinedButton.icon(onPressed: _rafraichir, icon: const Icon(Icons.refresh, size: 18), label: const Text('Actualiser'))],
      ),
      AsyncVue<Map<String, dynamic>>(
        valeur: ref.watch(resumeBaseProvider),
        onReessayer: () => ref.invalidate(resumeBaseProvider),
        chargement: const Squelette(hauteur: 120, rayon: 16),
        donnees: (r) => Builder(builder: (context) {
          final disponible = largeurContenu(context);
          final colonnes = disponible >= 1000 ? 4 : (disponible >= 560 ? 2 : 1);
          final largeur = ((disponible - 16 * (colonnes - 1)) / colonnes).floorToDouble();
          final invalides = (r['nb_invalides'] as num?)?.toInt() ?? 0;
          return Wrap(spacing: 16, runSpacing: 16, children: [
            SizedBox(width: largeur, child: StatCard(titre: 'Tables', valeur: '${r['nb_tables']}', icone: Icons.table_chart_outlined)),
            SizedBox(
              width: largeur,
              child: StatCard(titre: 'Packages', valeur: '${r['nb_packages']}', icone: Icons.inventory_2_outlined, couleur: const Color(0xFF0EA5E9)),
            ),
            SizedBox(
              width: largeur,
              child: StatCard(titre: 'Triggers', valeur: '${r['nb_triggers']}', icone: Icons.bolt_outlined, couleur: Couleurs.alerte),
            ),
            SizedBox(
              width: largeur,
              child: StatCard(
                titre: 'Objets invalides',
                valeur: '$invalides',
                icone: invalides == 0 ? Icons.verified_outlined : Icons.error_outline,
                couleur: invalides == 0 ? Couleurs.succes : Couleurs.erreur,
                detail: invalides == 0 ? 'tout compile' : 'à recompiler',
              ),
            ),
          ]);
        }),
      ),
      const SizedBox(height: 20),
      SegmentedTabs(onglets: const ['Tables', 'Objets PL/SQL', 'Journal'], index: _onglet, onChanged: (i) => setState(() => _onglet = i)),
      const SizedBox(height: 16),
      switch (_onglet) {
        0 => AsyncVue<List<Map<String, dynamic>>>(
            valeur: ref.watch(tablesProvider),
            onReessayer: () => ref.invalidate(tablesProvider),
            chargement: const Squelette(hauteur: 300, rayon: 16),
            donnees: (tables) => DataTableCard(
              colonnes: const ['Table', 'Lignes'],
              lignes: [
                for (final t in tables)
                  DataRow(cells: [
                    DataCell(Text(t['table_nom'], style: Polices.code())),
                    DataCell(Text('${t['nb_lignes']}')),
                  ]),
              ],
            ),
          ),
        1 => AsyncVue<List<Map<String, dynamic>>>(
            valeur: ref.watch(objetsProvider),
            onReessayer: () => ref.invalidate(objetsProvider),
            chargement: const Squelette(hauteur: 300, rayon: 16),
            donnees: (objets) => DataTableCard(
              colonnes: const ['Objet', 'Type', 'Statut', 'Dernière modification'],
              lignes: [
                for (final o in objets)
                  DataRow(cells: [
                    DataCell(Text(o['nom'], style: Polices.code())),
                    DataCell(Text(o['type'])),
                    DataCell(StatusBadge(o['statut'])),
                    DataCell(Text(dateCourte(DateTime.tryParse('${o['derniere_modif']}')))),
                  ]),
              ],
            ),
          ),
        _ => AsyncVue<List<Map<String, dynamic>>>(
            valeur: ref.watch(journalProvider),
            onReessayer: () => ref.invalidate(journalProvider),
            chargement: const Squelette(hauteur: 300, rayon: 16),
            donnees: (lignes) => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Couleurs.journalFond, borderRadius: BorderRadius.circular(Mesures.rayonCarte)),
              child: lignes.isEmpty
                  ? Text('-- JOURNAL_AUDIT est vide', style: Polices.code(couleur: const Color(0xFF94A3B8)))
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('-- 20 dernières lignes de JOURNAL_AUDIT (triggers d\'audit)',
                          style: Polices.code(couleur: const Color(0xFF94A3B8))),
                      const SizedBox(height: 10),
                      for (final l in lignes)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: SelectableText.rich(TextSpan(style: Polices.code(taille: 12.5, couleur: const Color(0xFFE2E8F0)), children: [
                            TextSpan(text: '${'${l['date_op']}'.replaceFirst('T', ' ').split('.').first}  ',
                                style: const TextStyle(color: Color(0xFF94A3B8))),
                            TextSpan(
                              text: '${'${l['operation']}'.padRight(6)} ',
                              style: TextStyle(
                                color: switch (l['operation']) {
                                  'INSERT' => const Color(0xFF4ADE80),
                                  'DELETE' => const Color(0xFFF87171),
                                  _ => const Color(0xFFFBBF24),
                                },
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: '${'${l['table_nom']}'.padRight(14)} ', style: const TextStyle(color: Color(0xFFA5B4FC))),
                            TextSpan(text: '${l['utilisateur']}  ', style: const TextStyle(color: Color(0xFF94A3B8))),
                            TextSpan(text: '${l['details'] ?? ''}'),
                          ])),
                        ),
                    ]),
            ),
          ),
      },
    ]);
  }
}
