import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/session.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Tableau de bord : v_tableau_bord, v_activite_7j, v_progression_matiere.
class TableauBordScreen extends ConsumerWidget {
  const TableauBordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nom = ref.watch(sessionProvider).utilisateur?.nom.split(' ').first ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(titre: 'Bonjour $nom', sousTitre: 'Voici où tu en es dans tes révisions.'),
      AsyncVue<TableauBord>(
        valeur: ref.watch(tableauBordProvider),
        onReessayer: () => ref.invalidate(tableauBordProvider),
        donnees: (t) => _Contenu(t),
      ),
    ]);
  }
}

class _Contenu extends StatelessWidget {
  const _Contenu(this.t);
  final TableauBord t;

  @override
  Widget build(BuildContext context) {
    final taux = t.tauxReussite;
    final cartes = [
      StatCard(
        titre: 'Documents indexés',
        valeur: '${t.nbDocumentsIndexes}',
        icone: Icons.description_outlined,
        detail: '${t.matieres.length} matière(s)',
      ),
      StatCard(
        titre: 'QCM passés',
        valeur: '${t.nbQcmPasses}',
        icone: Icons.quiz_outlined,
        couleur: const Color(0xFF0EA5E9),
        detail: 'tentatives terminées',
      ),
      StatCard(
        titre: 'Taux de réussite',
        valeur: taux == null ? '—' : '${taux.round()} %',
        icone: Icons.track_changes,
        couleur: Couleurs.succes,
        detail: 'bonnes réponses',
        visuel: _Anneau(valeur: (taux ?? 0) / 100),
      ),
      StatCard(
        titre: 'Série de révision',
        valeur: '${t.serieJours} j',
        icone: Icons.local_fire_department_outlined,
        couleur: Couleurs.alerte,
        detail: '${t.cartesDues} carte(s) due(s)',
      ),
    ];

    return Builder(builder: (context) {
      final disponible = largeurContenu(context);
      final colonnes = disponible >= 1000 ? 4 : (disponible >= 560 ? 2 : 1);
      final largeur = ((disponible - 16 * (colonnes - 1)) / colonnes).floorToDouble();
      final deuxColonnes = disponible >= 900;
      final graphique = SectionCard(
        titre: 'Cartes revues sur 7 jours',
        sousTitre: 'Historique des révisions SM-2',
        child: SizedBox(height: 220, child: _Graphique(t.activite)),
      );
      final reprendre = _Reprendre(t);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 16, runSpacing: 16, children: [
          for (final carte in cartes) SizedBox(width: largeur, child: carte),
        ]),
        const SizedBox(height: 16),
        if (deuxColonnes)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(flex: 3, child: graphique),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: reprendre),
            ]),
          )
        else ...[
          graphique,
          const SizedBox(height: 16),
          reprendre,
        ],
        const SizedBox(height: 16),
        _ScoreParMatiere(t.matieres),
      ]);
    });
  }
}

class _Anneau extends StatelessWidget {
  const _Anneau({required this.valeur});
  final double valeur;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: CircularProgressIndicator(
        value: valeur.clamp(0, 1),
        strokeWidth: 7,
        backgroundColor: Couleurs.neutreClair,
        valueColor: const AlwaysStoppedAnimation(Couleurs.succes),
        strokeCap: StrokeCap.round,
      ),
    );
  }
}

class _Graphique extends StatelessWidget {
  const _Graphique(this.jours);
  final List<JourActivite> jours;

  static const _nomsJours = ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];

  @override
  Widget build(BuildContext context) {
    final maxi = jours.fold<int>(0, (m, j) => math.max(m, j.nbCartes));
    return BarChart(BarChartData(
      maxY: (maxi + 1).toDouble(),
      borderData: FlBorderData(show: false),
      gridData: FlGridData(
        drawVerticalLine: false,
        horizontalInterval: 1,
        getDrawingHorizontalLine: (_) => const FlLine(color: Couleurs.bordure, strokeWidth: 1),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 28,
            interval: 1,
            getTitlesWidget: (v, _) => Text('${v.toInt()}', style: Polices.secondaire(taille: 11)),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, _) {
              final i = v.toInt();
              if (i < 0 || i >= jours.length) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_nomsJours[jours[i].jour.weekday - 1], style: Polices.secondaire(taille: 11)),
              );
            },
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < jours.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: jours[i].nbCartes.toDouble(),
              width: 22,
              color: i == jours.length - 1 ? Couleurs.primaire : Couleurs.primaire.withValues(alpha: 0.35),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            ),
          ]),
      ],
    ));
  }
}

class _Reprendre extends StatelessWidget {
  const _Reprendre(this.t);
  final TableauBord t;

  @override
  Widget build(BuildContext context) {
    final doc = t.dernierDocument;
    final tentative = t.derniereTentative;
    Widget ligne(IconData icone, String titre, String detail, String bouton, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(color: Couleurs.bordure),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              Icon(icone, color: Couleurs.primaire),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titre, style: const TextStyle(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(detail, style: Polices.secondaire(taille: 12)),
                ]),
              ),
              TextButton(onPressed: onTap, child: Text(bouton)),
            ]),
          ),
        );

    return SectionCard(
      titre: 'Reprendre',
      sousTitre: 'Là où tu t\'es arrêté',
      child: Column(children: [
        if (doc != null)
          ligne(Icons.description_outlined, doc.titre, '${doc.matiere} · ${doc.nbPages ?? '?'} pages', 'Ouvrir',
              () => context.go('/documents/${doc.id}')),
        if (tentative != null)
          ligne(
            Icons.quiz_outlined,
            tentative['qcm'] ?? 'QCM',
            tentative['statut'] == 'EN_COURS'
                ? 'En cours · ${tentative['nb_reponses']}/${tentative['nb_questions']} réponses'
                : 'Score ${tentative['score'] ?? '—'} %',
            'Refaire',
            () => context.go('/qcm/${tentative['qcm_id']}'),
          ),
        ligne(Icons.style_outlined, 'Révision du jour', '${t.cartesDues} carte(s) à revoir', 'Réviser',
            () => context.go('/revision')),
      ]),
    );
  }
}

class _ScoreParMatiere extends StatelessWidget {
  const _ScoreParMatiere(this.matieres);
  final List<Matiere> matieres;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      titre: 'Score par matière',
      sousTitre: 'Moyenne des QCM terminés (v_progression_matiere)',
      child: matieres.isEmpty
          ? EmptyState(
              icone: Icons.folder_open,
              titre: 'Aucune matière',
              message: 'Crée une matière puis importe un cours pour commencer.',
              action: FilledButton(onPressed: () => context.go('/matieres'), child: const Text('Créer une matière')),
            )
          : Column(children: [
              for (final m in matieres)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: couleurHex(m.couleur), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(width: 200, child: Text(m.nom, overflow: TextOverflow.ellipsis)),
                    Expanded(
                      child: BarreProgression(valeur: (m.scoreMoyen ?? 0) / 100, couleur: couleurHex(m.couleur)),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 56,
                      child: Text(m.scoreMoyen == null ? '—' : '${m.scoreMoyen!.round()} %',
                          textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ),
            ]),
    );
  }
}
