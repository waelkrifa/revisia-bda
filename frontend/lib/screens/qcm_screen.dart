import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api_client.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

class QcmScreen extends ConsumerWidget {
  const QcmScreen({super.key, required this.qcmId});
  final int? qcmId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (qcmId == null) return const _ListeQcm();
    return _PassageQcm(key: ValueKey(qcmId), qcmId: qcmId!);
  }
}

class _ListeQcm extends ConsumerWidget {
  const _ListeQcm();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const EnTete(titre: 'QCM', sousTitre: 'Entraîne-toi : chaque erreur devient une carte de révision SM-2.'),
      AsyncVue<List<Map<String, dynamic>>>(
        valeur: ref.watch(listeQcmProvider),
        onReessayer: () => ref.invalidate(listeQcmProvider),
        donnees: (liste) => liste.isEmpty
            ? SectionCard(
                child: EmptyState(
                  icone: Icons.quiz_outlined,
                  titre: 'Aucun QCM',
                  message: 'Ouvre un document indexé et génère un QCM depuis l\'onglet QCM.',
                  action: FilledButton(onPressed: () => context.go('/documents'), child: const Text('Voir les documents')),
                ),
              )
            : DataTableCard(
                colonnes: const ['QCM', 'Matière', 'Document', 'Questions', 'Difficulté', ''],
                lignes: [
                  for (final q in liste)
                    DataRow(cells: [
                      DataCell(Text(q['titre'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(q['matiere'] ?? '')),
                      DataCell(SizedBox(width: 220, child: Text(q['document'] ?? '', overflow: TextOverflow.ellipsis))),
                      DataCell(Text('${q['nb_questions_saisies']}')),
                      DataCell(StatusBadge(q['difficulte'] ?? '', libelle: q['difficulte'])),
                      DataCell(FilledButton(onPressed: () => context.go('/qcm/${q['qcm_id']}'), child: const Text('Commencer'))),
                    ]),
                ],
              ),
      ),
    ]);
  }
}

class _PassageQcm extends ConsumerStatefulWidget {
  const _PassageQcm({super.key, required this.qcmId});
  final int qcmId;

  @override
  ConsumerState<_PassageQcm> createState() => _PassageQcmState();
}

class _PassageQcmState extends ConsumerState<_PassageQcm> {
  QcmPublic? _qcm;
  int? _tentativeId;
  Object? _erreur;
  int _index = 0;
  final Map<int, int> _reponses = {}; // question_id -> choix_id
  bool _envoi = false;
  ResultatTentative? _resultat;

  @override
  void initState() {
    super.initState();
    // chargement après la première frame : pas de setState pendant le
    // montage de l'écran (navigation go_router)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _charger();
    });
  }

  Future<void> _charger() async {
    setState(() {
      _erreur = null;
      _qcm = null;
    });
    try {
      final api = ref.read(apiProvider);
      final qcm = await api.qcm(widget.qcmId);
      if (!context.mounted) return;
      final tentative = await api.demarrerTentative(widget.qcmId); // pkg_qcm.demarrer_tentative
      if (!context.mounted) return;
      setState(() {
        _qcm = qcm;
        _tentativeId = tentative;
        _index = 0;
        _reponses.clear();
        _resultat = null;
      });
      ref.invalidate(tableauBordProvider);
    } catch (e) {
      if (!context.mounted) return;
      setState(() => _erreur = e);
    }
  }

  Future<void> _choisir(Question q, Choix c) async {
    final tentative = _tentativeId;
    if (tentative == null) return; // tentative pas encore démarrée
    final messager = ScaffoldMessenger.of(context);
    setState(() => _reponses[q.id] = c.id);
    try {
      await ref.read(apiProvider).repondre(tentative, q.id, c.id); // trigger trg_reponse_correction
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    }
  }

  Future<void> _terminer() async {
    final qcm = _qcm;
    final tentative = _tentativeId;
    if (qcm == null || tentative == null) return;
    final messager = ScaffoldMessenger.of(context);
    final manquantes = qcm.questions.length - _reponses.length;
    if (manquantes > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Terminer le QCM ?'),
          content: Text('$manquantes question(s) sans réponse seront comptées fausses.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continuer')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Terminer')),
          ],
        ),
      );
      if (!context.mounted) return;
      if (ok != true) return;
    }
    setState(() => _envoi = true);
    try {
      final r = await ref.read(apiProvider).terminer(tentative);
      if (!context.mounted) return;
      setState(() => _resultat = r);
      rafraichirApprentissage(ref);
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_erreur != null) return ErreurVue(erreur: _erreur!, onReessayer: _charger);
    final qcm = _qcm;
    if (qcm == null) return const SqueletteEcran(cartes: 0);
    if (qcm.questions.isEmpty) {
      return const EmptyState(icone: Icons.quiz_outlined, titre: 'QCM vide', message: 'Ce QCM ne contient aucune question.');
    }
    if (_resultat != null) return _Resultat(qcm: qcm, resultat: _resultat!, onRecommencer: _charger);

    final q = qcm.questions[_index];
    final question = SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Question ${_index + 1} sur ${qcm.questions.length}', style: Polices.secondaire()),
        const SizedBox(height: 10),
        Text(q.enonce, style: Polices.titre(18, poids: FontWeight.w600)),
        const SizedBox(height: 20),
        for (final c in q.choix)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _BoutonChoix(choix: c, choisi: _reponses[q.id] == c.id, onTap: () => _choisir(q, c)),
          ),
        const SizedBox(height: 8),
        Row(children: [
          OutlinedButton.icon(
            onPressed: _index == 0 ? null : () => setState(() => _index--),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Précédente'),
          ),
          const Spacer(),
          if (_index < qcm.questions.length - 1)
            FilledButton.icon(
              onPressed: () => setState(() => _index++),
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: const Text('Suivante'),
            )
          else
            FilledButton.icon(
              onPressed: _envoi ? null : _terminer,
              icon: const Icon(Icons.check, size: 18),
              label: Text(_envoi ? 'Correction…' : 'Terminer'),
            ),
        ]),
      ]),
    );
    final progression = SectionCard(
      titre: 'Progression',
      sousTitre: '${_reponses.length} / ${qcm.questions.length} réponses',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        BarreProgression(valeur: _reponses.length / qcm.questions.length),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < qcm.questions.length; i++)
            InkWell(
              onTap: () => setState(() => _index = i),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == _index
                      ? Couleurs.primaire
                      : (_reponses.containsKey(qcm.questions[i].id) ? Couleurs.primaireClair : Couleurs.fond),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: i == _index ? Couleurs.primaire : Couleurs.bordure),
                ),
                child: Text('${i + 1}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: i == _index ? Colors.white : Couleurs.texte)),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: _envoi ? null : _terminer, child: const Text('Terminer maintenant')),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(titre: qcm.titre, sousTitre: '${qcm.matiere} · ${qcm.document} · ${qcm.difficulte}'),
      if (largeurContenu(context) < 900)
        Column(children: [question, const SizedBox(height: 16), progression])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: question),
          const SizedBox(width: 16),
          Expanded(flex: 1, child: progression),
        ]),
    ]);
  }
}

class _BoutonChoix extends StatelessWidget {
  const _BoutonChoix({required this.choix, required this.choisi, required this.onTap});
  final Choix choix;
  final bool choisi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: choisi ? Couleurs.primaireClair : Couleurs.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: choisi ? Couleurs.primaire : Couleurs.bordure, width: choisi ? 1.5 : 1),
        ),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: choisi ? Couleurs.primaire : Couleurs.fond,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(choix.lettre,
                style: TextStyle(fontWeight: FontWeight.w700, color: choisi ? Colors.white : Couleurs.texte)),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(choix.libelle, style: const TextStyle(fontSize: 14))),
        ]),
      ),
    );
  }
}

class _Resultat extends StatelessWidget {
  const _Resultat({required this.qcm, required this.resultat, required this.onRecommencer});
  final QcmPublic qcm;
  final ResultatTentative resultat;
  final VoidCallback onRecommencer;

  @override
  Widget build(BuildContext context) {
    final justes = resultat.correction.where((c) => c.estJuste).length;
    final couleur = resultat.score >= 60 ? Couleurs.succes : Couleurs.alerte;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(titre: 'Résultat : ${qcm.titre}', sousTitre: '$justes bonne(s) réponse(s) sur ${resultat.correction.length}'),
      SectionCard(
        child: Wrap(spacing: 24, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 110,
            height: 110,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: resultat.score / 100,
                  strokeWidth: 10,
                  backgroundColor: Couleurs.neutreClair,
                  valueColor: AlwaysStoppedAnimation(couleur),
                  strokeCap: StrokeCap.round,
                ),
              ),
              Text('${resultat.score.round()} %', style: Polices.titre(24, couleur: couleur)),
            ]),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(resultat.score >= 60 ? 'Bien joué !' : 'Encore un effort', style: Polices.titre(20)),
              const SizedBox(height: 6),
              Text(
                'Score calculé par Oracle (trigger composé trg_tentative_score). '
                '${resultat.nbCartes} carte(s) de révision créée(s) pour les erreurs.',
                style: Polices.secondaire(taille: 14),
              ),
            ]),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: onRecommencer, icon: const Icon(Icons.replay, size: 18), label: const Text('Recommencer')),
            FilledButton.icon(
              onPressed: () => context.go('/revision'),
              icon: const Icon(Icons.style_outlined, size: 18),
              label: const Text('Réviser les erreurs'),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(
        titre: 'Correction',
        child: Column(children: [
          for (final c in resultat.correction)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.estJuste ? Couleurs.succes.withValues(alpha: 0.4) : Couleurs.erreur.withValues(alpha: 0.4)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text('${c.numero}. ${c.enonce}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  StatusBadge(c.estJuste ? 'JUSTE' : 'FAUX'),
                ]),
                const SizedBox(height: 8),
                if (!c.estJuste)
                  Text('Ta réponse : ${c.choixDonne ?? 'aucune'}', style: const TextStyle(color: Couleurs.erreur, fontSize: 13)),
                Text('Bonne réponse : ${c.bonneReponse}', style: const TextStyle(color: Couleurs.succes, fontSize: 13)),
                if (c.explication != null) ...[
                  const SizedBox(height: 6),
                  Text(c.explication!, style: Polices.secondaire(taille: 13)),
                ],
                if (c.page != null) ...[
                  const SizedBox(height: 6),
                  StatusBadge('PAGE', libelle: 'p. ${c.page}'),
                ],
              ]),
            ),
        ]),
      ),
    ]);
  }
}
