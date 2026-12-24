import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api_client.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Matières : filtres, tableau (v_progression_matiere) et zone de dépôt d'un cours.
class MatieresScreen extends ConsumerStatefulWidget {
  const MatieresScreen({super.key, this.recherche, this.ouvrirDepot = false});
  final String? recherche;
  final bool ouvrirDepot;

  @override
  ConsumerState<MatieresScreen> createState() => _MatieresScreenState();
}

class _MatieresScreenState extends ConsumerState<MatieresScreen> {
  static const _filtres = ['Toutes', 'En cours', 'À revoir', 'Archivées'];
  int _filtre = 0;

  bool _garder(Matiere m) {
    final q = (widget.recherche ?? '').trim().toLowerCase();
    if (q.isNotEmpty && !m.nom.toLowerCase().contains(q)) return false;
    return switch (_filtre) {
      1 => m.statut == 'EN_COURS' || m.statut == 'NOUVELLE',
      2 => m.statut == 'A_REVOIR',
      3 => m.statut == 'ARCHIVEE',
      _ => true,
    };
  }

  Future<void> _nouvelleMatiere() async {
    final nom = TextEditingController();
    var couleur = '#4F46E5';
    const palette = ['#4F46E5', '#0EA5E9', '#15803D', '#C2410C', '#DB2777', '#7C3AED'];
    final messager = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Nouvelle matière'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: nom, autofocus: true, decoration: const InputDecoration(labelText: 'Nom')),
              const SizedBox(height: 16),
              Wrap(spacing: 8, children: [
                for (final c in palette)
                  GestureDetector(
                    onTap: () => setLocal(() => couleur = c),
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: couleurHex(c),
                      child: couleur == c ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                    ),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Créer')),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (ok != true || nom.text.trim().isEmpty) return;
    try {
      await ref.read(apiProvider).creerMatiere(nom.text.trim(), couleur);
      if (!context.mounted) return;
      rafraichirApprentissage(ref);
      afficherMessageVia(messager, 'Matière « ${nom.text.trim()} » créée');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    }
  }

  Future<void> _ouvrir(Matiere m) async {
    final messager = ScaffoldMessenger.of(context);
    final routeur = GoRouter.of(context);
    try {
      final docs = await ref.read(apiProvider).documents(matiereId: m.id);
      if (!context.mounted) return;
      if (docs.isEmpty) {
        afficherMessageVia(messager, 'Aucun document dans « ${m.nom} » : dépose un cours ci-dessous');
      } else {
        routeur.go('/documents/${docs.first.id}');
      }
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final matieres = ref.watch(matieresProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(
        titre: 'Matières',
        sousTitre: widget.recherche?.isNotEmpty == true
            ? 'Résultats pour « ${widget.recherche} »'
            : 'Tes matières, leurs documents et ta progression.',
        actions: [
          FilledButton.icon(onPressed: _nouvelleMatiere, icon: const Icon(Icons.add, size: 18), label: const Text('Nouvelle matière')),
        ],
      ),
      Wrap(spacing: 8, children: [
        for (var i = 0; i < _filtres.length; i++)
          ChoiceChip(
            label: Text(_filtres[i]),
            selected: _filtre == i,
            showCheckmark: false,
            shape: const StadiumBorder(side: BorderSide(color: Couleurs.bordure)),
            selectedColor: Couleurs.primaireClair,
            labelStyle: TextStyle(
              color: _filtre == i ? Couleurs.primaire : Couleurs.texte,
              fontWeight: FontWeight.w600,
            ),
            onSelected: (_) => setState(() => _filtre = i),
          ),
      ]),
      const SizedBox(height: 16),
      AsyncVue<List<Matiere>>(
        valeur: matieres,
        onReessayer: () => ref.invalidate(matieresProvider),
        donnees: (liste) {
          final visibles = liste.where(_garder).toList();
          if (liste.isEmpty) {
            return SectionCard(
              child: EmptyState(
                icone: Icons.folder_open,
                titre: 'Aucune matière',
                message: 'Une matière regroupe les cours d\'un même module.',
                action: FilledButton(onPressed: _nouvelleMatiere, child: const Text('Créer une matière')),
              ),
            );
          }
          return DataTableCard(
            colonnes: const ['Matière', 'Documents', 'QCM', 'Score moyen', 'Statut', 'Dernière activité', ''],
            lignes: [
              for (final m in visibles)
                DataRow(cells: [
                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: couleurHex(m.couleur), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Text(m.nom, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ])),
                  DataCell(Text('${m.nbDocuments}')),
                  DataCell(Text('${m.nbQcm}')),
                  DataCell(SizedBox(
                    width: 140,
                    child: Row(children: [
                      Expanded(child: BarreProgression(valeur: (m.scoreMoyen ?? 0) / 100, couleur: couleurHex(m.couleur))),
                      const SizedBox(width: 8),
                      Text(m.scoreMoyen == null ? '—' : '${m.scoreMoyen!.round()} %'),
                    ]),
                  )),
                  DataCell(StatusBadge(m.statut)),
                  DataCell(Text(dateCourte(m.derniereActivite))),
                  DataCell(OutlinedButton(onPressed: () => _ouvrir(m), child: const Text('Ouvrir'))),
                ]),
            ],
          );
        },
      ),
      const SizedBox(height: 16),
      _ZoneDepot(matieres: matieres.value ?? const [], miseEnAvant: widget.ouvrirDepot),
    ]);
  }
}

/// Dépôt d'un PDF / .md / .txt, avec les étapes d'indexation renvoyées par l'API.
class _ZoneDepot extends ConsumerStatefulWidget {
  const _ZoneDepot({required this.matieres, required this.miseEnAvant});
  final List<Matiere> matieres;
  final bool miseEnAvant;

  @override
  ConsumerState<_ZoneDepot> createState() => _ZoneDepotState();
}

class _ZoneDepotState extends ConsumerState<_ZoneDepot> {
  int? _matiereId;
  double? _progression;
  String? _fichier;
  List<String> _etapes = [];
  String? _erreur;
  int? _documentId;

  static const _etapesPrevues = ['Envoi du fichier', 'Extraction du texte', 'Découpage en passages', 'Embeddings', 'Enregistrement Oracle'];

  Future<void> _choisir() async {
    final matiereId = _matiereId ?? (widget.matieres.isNotEmpty ? widget.matieres.first.id : null);
    if (matiereId == null) {
      afficherMessage(context, 'Crée d\'abord une matière', erreur: true);
      return;
    }
    final fichier = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf', 'md', 'txt']);
    if (!context.mounted) return;
    if (fichier == null) return;
    final octets = await fichier.readAsBytes();
    if (!context.mounted) return;
    setState(() {
      _fichier = fichier.name;
      _progression = 0;
      _etapes = [];
      _erreur = null;
      _documentId = null;
    });
    try {
      final r = await ref.read(apiProvider).importer(matiereId, fichier.name, octets,
          onProgress: (p) {
            if (mounted) setState(() => _progression = p * 0.3);
          });
      if (!context.mounted) return;
      setState(() {
        _progression = 1;
        _etapes = List<String>.from(r['etapes']);
        _documentId = r['document_id'] as int;
      });
      rafraichirApprentissage(ref);
    } catch (e) {
      if (!context.mounted) return;
      setState(() {
        _progression = null;
        _erreur = messageErreur(e);
      });
      rafraichirApprentissage(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enCours = _progression != null && _progression! < 1;
    return SectionCard(
      titre: 'Importer un cours',
      sousTitre: 'PDF, Markdown ou texte : le texte est découpé en passages et vectorisé (384 dimensions).',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (widget.matieres.isNotEmpty)
          SizedBox(
            width: 320,
            child: DropdownButtonFormField<int>(
              initialValue: _matiereId ?? widget.matieres.first.id,
              decoration: const InputDecoration(labelText: 'Matière'),
              items: [for (final m in widget.matieres) DropdownMenuItem(value: m.id, child: Text(m.nom))],
              onChanged: (v) => setState(() => _matiereId = v),
            ),
          ),
        const SizedBox(height: 16),
        InkWell(
          onTap: enCours ? null : _choisir,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            decoration: BoxDecoration(
              color: widget.miseEnAvant ? Couleurs.primaireClair : Couleurs.fond,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Couleurs.primaire.withValues(alpha: 0.4), width: 1.5),
            ),
            child: Column(children: [
              const Icon(Icons.cloud_upload_outlined, size: 36, color: Couleurs.primaire),
              const SizedBox(height: 10),
              Text(_fichier ?? 'Clique pour choisir un fichier', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('PDF, .md ou .txt · 20 Mo maximum', style: Polices.secondaire(taille: 12)),
            ]),
          ),
        ),
        if (_progression != null) ...[
          const SizedBox(height: 16),
          enCours
              ? const LinearProgressIndicator(minHeight: 8, borderRadius: BorderRadius.all(Radius.circular(99)))
              : BarreProgression(valeur: 1, couleur: Couleurs.succes),
          const SizedBox(height: 12),
          for (var i = 0; i < _etapesPrevues.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Icon(
                  _etapes.isNotEmpty || (i == 0 && _progression! > 0)
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 18,
                  color: _etapes.isNotEmpty || (i == 0 && _progression! > 0) ? Couleurs.succes : Couleurs.texteSecondaire,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    i == 0 || _etapes.length < i ? _etapesPrevues[i] : _etapes[i - 1],
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ]),
            ),
        ],
        if (_erreur != null) ...[
          const SizedBox(height: 12),
          Text(_erreur!, style: const TextStyle(color: Couleurs.erreur)),
        ],
        if (_documentId != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => context.go('/documents/$_documentId'),
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: const Text('Ouvrir le document'),
          ),
        ],
      ]),
    );
  }
}
