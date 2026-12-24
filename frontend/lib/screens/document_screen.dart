import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api_client.dart';
import '../core/telechargement.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';
import '../widgets/fiche_vue.dart';

/// Les références « [p. X] » deviennent des liens « page:X » affichés en badges.
String _avecBadges(String markdown) =>
    markdown.replaceAllMapped(RegExp(r'\[p\.\s*(\d+)\]'), (m) => '[p. ${m[1]}](page:${m[1]})');

MarkdownStyleSheet _styleMarkdown(BuildContext context) => MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      h1: Polices.titre(20),
      h2: Polices.titre(16, poids: FontWeight.w600),
      p: const TextStyle(fontSize: 14, height: 1.55, color: Couleurs.texte),
      listBullet: const TextStyle(fontSize: 14, height: 1.55),
      a: const TextStyle(
        color: Couleurs.primaire,
        backgroundColor: Couleurs.primaireClair,
        fontWeight: FontWeight.w600,
        fontSize: 12,
        decoration: TextDecoration.none,
      ),
      code: Polices.code(taille: 13, couleur: Couleurs.texte),
      codeblockDecoration: BoxDecoration(color: Couleurs.fond, borderRadius: BorderRadius.circular(10)),
    );

class DocumentScreen extends ConsumerWidget {
  const DocumentScreen({super.key, required this.documentId});
  final int? documentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (documentId == null) return const _ListeDocuments();
    return AsyncVue<Document>(
      valeur: ref.watch(documentProvider(documentId!)),
      onReessayer: () => ref.invalidate(documentProvider(documentId!)),
      donnees: (doc) => _Document(doc: doc),
    );
  }
}

/// « Document ouvert » sans document choisi : liste de tous les documents.
class _ListeDocuments extends ConsumerWidget {
  const _ListeDocuments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const EnTete(titre: 'Documents', sousTitre: 'Choisis un document pour réviser sa fiche, ses QCM et poser des questions.'),
      AsyncVue<List<Document>>(
        valeur: ref.watch(documentsProvider),
        onReessayer: () => ref.invalidate(documentsProvider),
        donnees: (docs) => docs.isEmpty
            ? SectionCard(
                child: EmptyState(
                  icone: Icons.upload_file,
                  titre: 'Aucun document',
                  message: 'Importe ton premier cours depuis l\'écran Matières.',
                  action: FilledButton(onPressed: () => context.go('/matieres?depot=1'), child: const Text('Importer un cours')),
                ),
              )
            : DataTableCard(
                colonnes: const ['Document', 'Matière', 'Pages', 'Passages', 'Statut', 'Importé', ''],
                lignes: [
                  for (final d in docs)
                    DataRow(cells: [
                      DataCell(Text(d.titre, style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text(d.matiere)),
                      DataCell(Text('${d.nbPages ?? '—'}')),
                      DataCell(Text('${d.nbPassages}')),
                      DataCell(StatusBadge(d.statut)),
                      DataCell(Text(dateCourte(d.dateImport))),
                      DataCell(OutlinedButton(onPressed: () => context.go('/documents/${d.id}'), child: const Text('Ouvrir'))),
                    ]),
                ],
              ),
      ),
    ]);
  }
}

class _Document extends ConsumerStatefulWidget {
  const _Document({required this.doc});
  final Document doc;

  @override
  ConsumerState<_Document> createState() => _DocumentState();
}

class _DocumentState extends ConsumerState<_Document> {
  int _onglet = 0;
  List<Passage>? _passagesCites; // passages de la dernière génération / recherche
  String _titrePassages = 'Passages du document';
  int? _pageSurlignee;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(dernierDocumentProvider.notifier).definir(widget.doc.id));
  }

  void _montrerPassages(List<Passage> passages, String titre) => setState(() {
        _passagesCites = passages;
        _titrePassages = titre;
        _pageSurlignee = null;
      });

  void _surlignerPage(int page) => setState(() => _pageSurlignee = page);

  /// Clic sur un badge « p. X » de la fiche : passages de la page dans une
  /// boîte de dialogue, avec un lien vers l'onglet Sources.
  Future<void> _ouvrirPage(int page) async {
    final versSources = await showDialog<bool>(
      context: context,
      builder: (context) => _DialoguePassages(doc: widget.doc, page: page, cites: _passagesCites),
    );
    if (!mounted) return;
    if (versSources == true) {
      setState(() {
        _onglet = 3;
        _pageSurlignee = page;
      });
    }
  }

  Future<void> _supprimer() async {
    final messager = ScaffoldMessenger.of(context);
    final routeur = GoRouter.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer le document ?'),
        content: const Text('Ses passages, fiches et QCM seront supprimés (ON DELETE CASCADE).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (ok != true) return;
    try {
      await ref.read(apiProvider).supprimerDocument(widget.doc.id);
      if (!context.mounted) return;
      rafraichirApprentissage(ref);
      routeur.go('/documents');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    final contenu = switch (_onglet) {
      0 => _OngletFiche(doc: doc, onPassages: _montrerPassages, onPage: _ouvrirPage),
      1 => _OngletQcm(doc: doc),
      _ => _OngletExpliquer(doc: doc, onPassages: _montrerPassages, onPage: _surlignerPage),
    };
    final panneau = _PanneauPassages(
      doc: doc,
      cites: _passagesCites,
      titre: _titrePassages,
      pageSurlignee: _pageSurlignee,
      limite: _onglet == 3 ? null : 8,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      EnTete(
        titre: doc.titre,
        sousTitre: '${doc.matiere} · ${doc.nbPages ?? '?'} pages · ${doc.nbPassages} passages · ${doc.typeSource}',
        actions: [
          StatusBadge(doc.statut),
          OutlinedButton.icon(onPressed: _supprimer, icon: const Icon(Icons.delete_outline, size: 18), label: const Text('Supprimer')),
        ],
      ),
      SegmentedTabs(
        onglets: const ['Fiche', 'QCM', 'Expliquer', 'Sources'],
        index: _onglet,
        onChanged: (i) => setState(() => _onglet = i),
      ),
      const SizedBox(height: 16),
      // la fiche occupe toute la largeur (sommaire à droite sur grand écran),
      // l'onglet Sources aussi ; QCM et Expliquer gardent le panneau des passages
      if (_onglet == 0)
        contenu
      else if (_onglet == 3)
        panneau
      else if (largeurContenu(context) < 900)
        Column(children: [contenu, const SizedBox(height: 16), panneau])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: contenu),
          const SizedBox(width: 16),
          Expanded(flex: 2, child: panneau),
        ]),
    ]);
  }
}

class _OngletFiche extends ConsumerStatefulWidget {
  const _OngletFiche({required this.doc, required this.onPassages, required this.onPage});
  final Document doc;
  final void Function(List<Passage>, String) onPassages;
  final void Function(int) onPage;

  @override
  ConsumerState<_OngletFiche> createState() => _OngletFicheState();
}

class _OngletFicheState extends ConsumerState<_OngletFiche> {
  bool _generation = false;
  bool _telechargement = false;
  int _version = 0; // index dans la liste des fiches (0 = la plus récente)

  Future<void> _generer() async {
    final messager = ScaffoldMessenger.of(context);
    setState(() => _generation = true);
    try {
      final fiche = await ref.read(apiProvider).genererFiche(widget.doc.id);
      if (!context.mounted) return;
      ref.invalidate(fichesProvider(widget.doc.id));
      ref.invalidate(documentsProvider);
      setState(() => _version = 0);
      widget.onPassages(fiche.passages, 'Passages utilisés pour la fiche');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _generation = false);
    }
  }

  Future<void> _telecharger(Fiche fiche) async {
    final messager = ScaffoldMessenger.of(context);
    setState(() => _telechargement = true);
    try {
      final (octets, nom) = await ref.read(apiProvider).pdfFiche(fiche.id);
      if (!context.mounted) return;
      telechargerFichier(octets, nom);
      afficherMessageVia(messager, 'PDF téléchargé : $nom');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _telechargement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_generation) return const GenerationFicheEnCours();
    final peutGenerer = widget.doc.statut == 'INDEXE';
    return AsyncVue<List<Fiche>>(
      valeur: ref.watch(fichesProvider(widget.doc.id)),
      onReessayer: () => ref.invalidate(fichesProvider(widget.doc.id)),
      chargement: const SectionCard(child: Column(children: [
        Squelette(hauteur: 26, largeur: 320),
        SizedBox(height: 16),
        Squelette(hauteur: 90, rayon: 16),
        SizedBox(height: 12),
        Squelette(),
        SizedBox(height: 8),
        Squelette(largeur: 300),
      ])),
      donnees: (fiches) {
        if (fiches.isEmpty) {
          return SectionCard(
            child: EmptyState(
              icone: Icons.auto_stories_outlined,
              titre: 'Aucune fiche, génère la première',
              message: peutGenerer
                  ? 'RevisIA choisit 10 passages représentatifs (pkg_recherche) et rédige une fiche structurée : '
                      'résumé, notions, sections, pièges et mini-quiz, chaque élément avec sa page source.'
                  : 'Le document doit être indexé avant de générer une fiche (trigger trg_doc_statut_fiche).',
              action: FilledButton.icon(
                onPressed: peutGenerer ? _generer : null,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Générer la fiche'),
              ),
            ),
          );
        }
        final index = _version.clamp(0, fiches.length - 1);
        final fiche = fiches[index];
        if (fiche.structuree != null) {
          return FicheStructureeVue(
            fiche: fiche,
            versions: fiches,
            indexVersion: index,
            onVersion: (i) => setState(() => _version = i),
            onRegenerer: peutGenerer ? _generer : null,
            onTelecharger: () => _telecharger(fiche),
            telechargement: _telechargement,
            onPage: widget.onPage,
          );
        }
        return _AncienneFiche(
          fiche: fiche,
          versions: fiches,
          indexVersion: index,
          onVersion: (i) => setState(() => _version = i),
          onConvertir: peutGenerer ? _generer : null,
          onPage: widget.onPage,
        );
      },
    );
  }
}

/// Ancienne fiche Markdown (avant FICHE.CONTENU_JSON) : affichée comme avant,
/// avec un bouton qui la régénère au nouveau format.
class _AncienneFiche extends StatelessWidget {
  const _AncienneFiche({
    required this.fiche,
    required this.versions,
    required this.indexVersion,
    required this.onVersion,
    required this.onConvertir,
    required this.onPage,
  });
  final Fiche fiche;
  final List<Fiche> versions;
  final int indexVersion;
  final void Function(int) onVersion;
  final VoidCallback? onConvertir;
  final void Function(int) onPage;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Couleurs.primaireClair,
          borderRadius: BorderRadius.circular(Mesures.rayonCarte),
          border: Border.all(color: const Color(0xFFC7D2FE)),
        ),
        child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Icon(Icons.info_outline, color: Couleurs.primaire),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: const Text(
              'Ancienne fiche au format Markdown. Convertis-la pour profiter de la nouvelle mise en page '
              'et de l\'export PDF.',
              style: TextStyle(fontSize: 14, height: 1.45),
            ),
          ),
          FilledButton.icon(
            onPressed: onConvertir,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Convertir au nouveau format'),
          ),
          if (versions.length > 1)
            DropdownButton<int>(
              value: indexVersion,
              underline: const SizedBox(),
              items: [
                for (var i = 0; i < versions.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text('Version ${versions.length - i} · ${dateFiche(versions[i].date)}'
                        '${versions[i].structuree == null ? ' (Markdown)' : ''}'),
                  ),
              ],
              onChanged: (v) => v == null ? null : onVersion(v),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(
        titre: 'Fiche de révision',
        sousTitre: 'Générée ${dateCourte(fiche.date)} · ${versions.length} version(s)',
        child: MarkdownBody(
          data: _avecBadges(fiche.contenu),
          styleSheet: _styleMarkdown(context),
          selectable: true,
          onTapLink: (_, href, _) {
            if (href != null && href.startsWith('page:')) onPage(int.parse(href.substring(5)));
          },
        ),
      ),
    ]);
  }
}

/// Passages d'une page, ouverts depuis un badge « p. X ».
class _DialoguePassages extends ConsumerWidget {
  const _DialoguePassages({required this.doc, required this.page, required this.cites});
  final Document doc;
  final int page;
  final List<Passage>? cites;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget liste(List<Passage> tous) {
      final passages = tous.where((p) => p.page == page).toList();
      if (passages.isEmpty) {
        return Text('Aucun passage indexé pour la page $page.', style: Polices.secondaire(taille: 14));
      }
      return Column(mainAxisSize: MainAxisSize.min, children: [
        for (final p in passages)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Couleurs.fond,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Couleurs.bordure),
            ),
            child: SelectableText(p.contenu, style: const TextStyle(fontSize: 13.5, height: 1.55)),
          ),
      ]);
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Mesures.rayonCarte)),
      title: Row(children: [
        StatusBadge('PAGE', libelle: 'p. $page'),
        const SizedBox(width: 10),
        Expanded(child: Text('Passage source', style: Polices.titre(18))),
      ]),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: AsyncVue<List<Passage>>(
            valeur: ref.watch(passagesProvider(doc.id)),
            onReessayer: () => ref.invalidate(passagesProvider(doc.id)),
            chargement: const Column(children: [Squelette(hauteur: 80), SizedBox(height: 10), Squelette(hauteur: 80)]),
            donnees: liste,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Voir dans Sources')),
        FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Fermer')),
      ],
    );
  }
}

class _OngletQcm extends ConsumerStatefulWidget {
  const _OngletQcm({required this.doc});
  final Document doc;

  @override
  ConsumerState<_OngletQcm> createState() => _OngletQcmState();
}

class _OngletQcmState extends ConsumerState<_OngletQcm> {
  int _nb = 5;
  String _difficulte = 'MOYEN';
  bool _generation = false;

  Future<void> _generer() async {
    // récupérés avant l'await : l'onglet peut être démonté pendant la génération
    final messager = ScaffoldMessenger.of(context);
    final routeur = GoRouter.of(context);
    setState(() => _generation = true);
    try {
      final r = await ref.read(apiProvider).genererQcm(widget.doc.id, _nb, _difficulte);
      if (!context.mounted) return;
      ref.invalidate(qcmDocumentProvider(widget.doc.id));
      ref.invalidate(listeQcmProvider);
      setState(() => _generation = false);
      // navigation après la frame en cours : l'écran QCM se monte hors de
      // la phase de build/layout de l'onglet
      WidgetsBinding.instance.addPostFrameCallback((_) => routeur.go('/qcm/${r['qcm_id']}'));
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted && _generation) setState(() => _generation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SectionCard(
        titre: 'Générer un QCM',
        sousTitre: 'Questions à 4 choix, une seule bonne réponse, chacune reliée à son passage source.',
        child: Wrap(spacing: 16, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 160,
            child: DropdownButtonFormField<int>(
              initialValue: _nb,
              decoration: const InputDecoration(labelText: 'Questions'),
              items: [for (final n in [3, 5, 8, 10]) DropdownMenuItem(value: n, child: Text('$n'))],
              onChanged: (v) => setState(() => _nb = v ?? 5),
            ),
          ),
          SegmentedTabs(
            onglets: const ['Facile', 'Moyen', 'Difficile'],
            index: ['FACILE', 'MOYEN', 'DIFFICILE'].indexOf(_difficulte),
            onChanged: (i) => setState(() => _difficulte = ['FACILE', 'MOYEN', 'DIFFICILE'][i]),
          ),
          FilledButton.icon(
            onPressed: _generation || widget.doc.statut != 'INDEXE' ? null : _generer,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: Text(_generation ? 'Génération…' : 'Générer'),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      AsyncVue<List<Map<String, dynamic>>>(
        valeur: ref.watch(qcmDocumentProvider(widget.doc.id)),
        onReessayer: () => ref.invalidate(qcmDocumentProvider(widget.doc.id)),
        chargement: const Squelette(hauteur: 120, rayon: 16),
        donnees: (liste) => liste.isEmpty
            ? const SectionCard(
                child: EmptyState(icone: Icons.quiz_outlined, titre: 'Aucun QCM', message: 'Génère un premier QCM ci-dessus.'))
            : SectionCard(
                titre: 'QCM de ce document',
                child: Column(children: [
                  for (final q in liste)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.quiz_outlined, color: Couleurs.primaire),
                      title: Text(q['titre'] ?? 'QCM', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${q['nb_questions_saisies']} questions · ${q['difficulte']}'),
                      trailing: FilledButton(onPressed: () => context.go('/qcm/${q['qcm_id']}'), child: const Text('Commencer')),
                    ),
                ]),
              ),
      ),
    ]);
  }
}

class _OngletExpliquer extends ConsumerStatefulWidget {
  const _OngletExpliquer({required this.doc, required this.onPassages, required this.onPage});
  final Document doc;
  final void Function(List<Passage>, String) onPassages;
  final void Function(int) onPage;

  @override
  ConsumerState<_OngletExpliquer> createState() => _OngletExpliquerState();
}

class _OngletExpliquerState extends ConsumerState<_OngletExpliquer> {
  final _question = TextEditingController();
  String? _reponse;
  bool _envoi = false;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _demander() async {
    if (_question.text.trim().length < 3) return;
    final messager = ScaffoldMessenger.of(context);
    setState(() => _envoi = true);
    try {
      final (reponse, passages) = await ref.read(apiProvider).expliquer(widget.doc.id, _question.text.trim());
      if (!context.mounted) return;
      setState(() => _reponse = reponse);
      widget.onPassages(passages, 'Passages les plus proches (recherche vectorielle)');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SectionCard(
        titre: 'Pose ta question',
        sousTitre: 'La question est vectorisée puis comparée aux passages du cours (VECTOR_DISTANCE, COSINE).',
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _question,
              decoration: const InputDecoration(hintText: 'Ex. : pourquoi le trigger composé évite-t-il ORA-04091 ?'),
              onSubmitted: (_) => _demander(),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(onPressed: _envoi ? null : _demander, child: Text(_envoi ? 'Recherche…' : 'Expliquer')),
        ]),
      ),
      const SizedBox(height: 16),
      if (_envoi)
        const SectionCard(child: Column(children: [Squelette(), SizedBox(height: 8), Squelette(), SizedBox(height: 8), Squelette(largeur: 260)]))
      else if (_reponse != null)
        SectionCard(
          titre: 'Explication pas à pas',
          child: MarkdownBody(
            data: _avecBadges(_reponse!),
            styleSheet: _styleMarkdown(context),
            selectable: true,
            onTapLink: (_, href, _) {
              if (href != null && href.startsWith('page:')) widget.onPage(int.parse(href.substring(5)));
            },
          ),
        )
      else
        const SectionCard(
          child: EmptyState(
            icone: Icons.lightbulb_outline,
            titre: 'Une explication qui cite ses sources',
            message: 'Chaque étape renvoie à la page du cours. Si le cours ne contient pas la réponse, RevisIA le dit.',
          ),
        ),
    ]);
  }
}

class _PanneauPassages extends ConsumerWidget {
  const _PanneauPassages({
    required this.doc,
    required this.cites,
    required this.titre,
    required this.pageSurlignee,
    this.limite = 8,
  });
  final Document doc;
  final List<Passage>? cites;
  final String titre;
  final int? pageSurlignee;

  /// Nombre de passages affichés (null = tous, onglet Sources).
  final int? limite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget liste(List<Passage> passages) => Column(children: [
          for (final p in passages)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pageSurlignee == p.page ? Couleurs.primaireClair : Couleurs.fond,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pageSurlignee == p.page ? Couleurs.primaire : Couleurs.bordure),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  StatusBadge('PAGE', libelle: 'p. ${p.page}'),
                  const Spacer(),
                  if (p.similarite != null)
                    Text('similarité ${(p.similarite! * 100).round()} %',
                        style: Polices.secondaire(taille: 12).copyWith(fontWeight: FontWeight.w600)),
                ]),
                const SizedBox(height: 8),
                Text(p.contenu, maxLines: limite == null ? null : 5, overflow: limite == null ? null : TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.45)),
              ]),
            ),
        ]);

    return SectionCard(
      titre: 'Passages sources',
      sousTitre: titre,
      child: cites != null
          ? liste(cites!)
          : AsyncVue<List<Passage>>(
              valeur: ref.watch(passagesProvider(doc.id)),
              onReessayer: () => ref.invalidate(passagesProvider(doc.id)),
              chargement: const Column(children: [Squelette(hauteur: 80), SizedBox(height: 10), Squelette(hauteur: 80)]),
              donnees: (p) => p.isEmpty
                  ? const EmptyState(icone: Icons.notes, titre: 'Aucun passage', message: 'Le document n\'est pas encore indexé.')
                  : liste(limite == null ? p : p.take(limite!).toList()),
            ),
    );
  }
}
