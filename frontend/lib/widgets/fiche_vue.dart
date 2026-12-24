import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';

import '../core/theme.dart';
import '../models/modeles.dart';
import 'communs.dart';

/// Couleurs des encadrés « Pièges » (orange) et « À retenir » (vert).
const _orangeFond = Color(0xFFFFF7ED);
const _orangeBordure = Color(0xFFFED7AA);
const _vertFond = Color(0xFFF0FDF4);
const _vertBordure = Color(0xFFBBF7D0);
const _indigoBordure = Color(0xFFC7D2FE);
const _codeFond = Color(0xFF0F172A);

const _mois = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

String dateFiche(DateTime? d) => d == null ? '—' : '${d.day} ${_mois[d.month - 1]} ${d.year}';

/// Badge « p. X » cliquable : ouvre le passage source de la page.
class BadgePage extends StatelessWidget {
  const BadgePage({super.key, required this.page, required this.onTap});
  final int page;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Voir le passage source (page $page)',
      child: Material(
        color: Couleurs.primaireClair,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => onTap(page),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Text('p. $page',
                style: const TextStyle(color: Couleurs.primaire, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}

/// Texte suivi de son badge de page, sur la même ligne.
Widget texteCite(String texte, int? page, void Function(int) onPage, {TextStyle? style}) {
  return Text.rich(TextSpan(children: [
    TextSpan(text: texte),
    if (page != null)
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(padding: const EdgeInsets.only(left: 6), child: BadgePage(page: page, onTap: onPage)),
      ),
  ]), style: style ?? const TextStyle(fontSize: 14, height: 1.55, color: Couleurs.texte));
}

/// Lignes de [colonnes] cartes de même hauteur (grille sans LayoutBuilder,
/// voir largeurContenu dans communs.dart).
Widget grille(List<Widget> cartes, int colonnes, {double espace = 12}) {
  return Column(children: [
    for (var i = 0; i < cartes.length; i += colonnes) ...[
      if (i > 0) SizedBox(height: espace),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + colonnes; j++) ...[
            if (j > i) SizedBox(width: espace),
            Expanded(child: j < cartes.length ? cartes[j] : const SizedBox()),
          ],
        ]),
      ),
    ],
  ]);
}

// ---------------------------------------------------------------------------
// Fiche structurée complète
// ---------------------------------------------------------------------------
class FicheStructureeVue extends StatefulWidget {
  const FicheStructureeVue({
    super.key,
    required this.fiche,
    required this.versions,
    required this.indexVersion,
    required this.onVersion,
    required this.onRegenerer,
    required this.onTelecharger,
    required this.telechargement,
    required this.onPage,
  });

  final Fiche fiche;
  final List<Fiche> versions;
  final int indexVersion;
  final void Function(int) onVersion;
  final VoidCallback? onRegenerer;
  final VoidCallback? onTelecharger;
  final bool telechargement;
  final void Function(int) onPage;

  @override
  State<FicheStructureeVue> createState() => _FicheStructureeVueState();
}

class _FicheStructureeVueState extends State<FicheStructureeVue> {
  final _cleContenu = GlobalKey();
  final Map<String, GlobalKey> _cles = {};
  final Set<int> _objectifsCoches = {};

  GlobalKey _cle(String id) => _cles.putIfAbsent(id, GlobalKey.new);

  @override
  void didUpdateWidget(FicheStructureeVue ancien) {
    super.didUpdateWidget(ancien);
    if (ancien.fiche.id != widget.fiche.id) _objectifsCoches.clear();
  }

  void _allerA(String id) {
    final c = _cles[id]?.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, alignment: 0.02);
    }
  }

  /// Entrées du sommaire : (identifiant, libellé, icône).
  List<(String, String, IconData)> _entrees(FicheStructuree f) => [
        ('resume', 'Résumé', Icons.auto_awesome_outlined),
        ('objectifs', 'Objectifs', Icons.flag_outlined),
        ('notions', 'Notions clés', Icons.lightbulb_outline),
        for (var i = 0; i < f.sections.length; i++) ('section$i', f.sections[i].titre, iconeSection(f.sections[i].titre, i)),
        if (f.comparaison != null) ('comparaison', f.comparaison!.titre, Icons.table_chart_outlined),
        if (f.exemple != null) ('exemple', 'Exemple', Icons.code),
        if (f.pieges.isNotEmpty) ('pieges', 'Pièges à éviter', Icons.warning_amber_rounded),
        ('retenir', 'À retenir', Icons.check_circle_outline),
        if (f.miniQuiz.isNotEmpty) ('quiz', 'Mini-quiz', Icons.style_outlined),
      ];

  @override
  Widget build(BuildContext context) {
    final f = widget.fiche.structuree!;
    final grandEcran = largeurContenu(context) >= 1100;
    // largeur utile du contenu (sommaire de 240 px + 20 px d'écart sur grand écran)
    final largeur = largeurContenu(context) - (grandEcran ? 260 : 0);

    final contenu = Column(key: _cleContenu, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Resume(key: _cle('resume'), texte: f.resume),
      const SizedBox(height: 16),
      _Bloc(
        key: _cle('objectifs'),
        titre: 'Objectifs',
        icone: Icons.flag_outlined,
        sousTitre: 'Coche ce que tu sais faire',
        child: Column(children: [
          for (var i = 0; i < f.objectifs.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _objectifsCoches.contains(i) ? _objectifsCoches.remove(i) : _objectifsCoches.add(i)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Checkbox(
                    value: _objectifsCoches.contains(i),
                    onChanged: (v) => setState(() => v == true ? _objectifsCoches.add(i) : _objectifsCoches.remove(i)),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(f.objectifs[i],
                        style: TextStyle(
                          fontSize: 14,
                          color: _objectifsCoches.contains(i) ? Couleurs.texteSecondaire : Couleurs.texte,
                          decoration: _objectifsCoches.contains(i) ? TextDecoration.lineThrough : null,
                        )),
                  ),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      _Bloc(
        key: _cle('notions'),
        titre: 'Notions clés',
        icone: Icons.lightbulb_outline,
        sousTitre: '${f.notions.length} notions, chacune reliée à sa page',
        child: grille(
          [for (final n in f.notions) _CarteNotion(notion: n, onPage: widget.onPage)],
          largeur >= 900 ? 3 : (largeur >= 560 ? 2 : 1),
        ),
      ),
      for (var i = 0; i < f.sections.length; i++) ...[
        const SizedBox(height: 16),
        _SectionRepliable(
          key: _cle('section$i'),
          numero: i + 1,
          titre: f.sections[i].titre,
          icone: iconeSection(f.sections[i].titre, i),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final p in f.sections[i].points)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    margin: const EdgeInsets.only(top: 8, right: 10),
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(color: Couleurs.primaire, shape: BoxShape.circle),
                  ),
                  Expanded(child: texteCite(p.texte, p.page, widget.onPage)),
                ]),
              ),
          ]),
        ),
      ],
      if (f.comparaison != null) ...[
        const SizedBox(height: 16),
        _Bloc(
          key: _cle('comparaison'),
          titre: f.comparaison!.titre,
          icone: Icons.table_chart_outlined,
          action: f.comparaison!.page == null ? null : BadgePage(page: f.comparaison!.page!, onTap: widget.onPage),
          child: _TableauComparatif(comparaison: f.comparaison!, largeur: largeur - 44), // padding 2×20, bordures carte et tableau
        ),
      ],
      if (f.exemple != null) ...[
        const SizedBox(height: 16),
        _Bloc(
          key: _cle('exemple'),
          titre: 'Exemple : ${f.exemple!.titre}',
          icone: Icons.code,
          action: f.exemple!.page == null ? null : BadgePage(page: f.exemple!.page!, onTap: widget.onPage),
          child: _ExempleCode(exemple: f.exemple!),
        ),
      ],
      if (f.pieges.isNotEmpty) ...[
        const SizedBox(height: 16),
        _Encadre(
          key: _cle('pieges'),
          titre: 'Pièges à éviter',
          icone: Icons.warning_amber_rounded,
          couleur: Couleurs.alerte,
          fond: _orangeFond,
          bordure: _orangeBordure,
          elements: [for (final p in f.pieges) texteCite(p.texte, p.page, widget.onPage)],
        ),
      ],
      const SizedBox(height: 16),
      _Encadre(
        key: _cle('retenir'),
        titre: 'À retenir',
        icone: Icons.check_circle_outline,
        couleur: Couleurs.succes,
        fond: _vertFond,
        bordure: _vertBordure,
        elements: [
          for (final a in f.aRetenir) Text(a, style: const TextStyle(fontSize: 14, height: 1.55, fontWeight: FontWeight.w500)),
        ],
      ),
      if (f.miniQuiz.isNotEmpty) ...[
        const SizedBox(height: 16),
        _Bloc(
          key: _cle('quiz'),
          titre: 'Mini-quiz',
          icone: Icons.style_outlined,
          sousTitre: 'Clique sur une carte pour la retourner',
          child: grille([
            for (var i = 0; i < f.miniQuiz.length; i++)
              _CarteQuiz(key: ValueKey('${widget.fiche.id}-$i'), numero: i + 1, question: f.miniQuiz[i], onPage: widget.onPage),
          ], largeur >= 640 ? 2 : 1),
        ),
      ],
    ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _EnTeteFiche(
        fiche: widget.fiche,
        versions: widget.versions,
        indexVersion: widget.indexVersion,
        onVersion: widget.onVersion,
        onRegenerer: widget.onRegenerer,
        onTelecharger: widget.onTelecharger,
        telechargement: widget.telechargement,
      ),
      const SizedBox(height: 16),
      if (grandEcran)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: contenu),
          const SizedBox(width: 20),
          SizedBox(
            width: 240,
            child: _Collant(cleContenu: _cleContenu, child: _Sommaire(entrees: _entrees(f), onTap: _allerA)),
          ),
        ])
      else
        contenu,
    ]);
  }
}

/// Icône d'une section, choisie d'après les mots de son titre.
IconData iconeSection(String titre, int index) {
  final t = titre.toLowerCase();
  const regles = <(List<String>, IconData)>[
    (['index', 'perform', 'optimis', 'rapid'], Icons.speed_outlined),
    (['sécurité', 'securite', 'droit', 'rôle', 'privil'], Icons.lock_outline),
    (['trigger', 'déclencheur', 'événement'], Icons.bolt_outlined),
    (['transaction', 'verrou', 'concurr'], Icons.sync_alt),
    (['exception', 'erreur'], Icons.error_outline),
    (['collection', 'liste', 'list', 'map', 'set', 'tableau'], Icons.view_list_outlined),
    (['classe', 'objet', 'héritage', 'interface', 'polymorph', 'encapsul'], Icons.account_tree_outlined),
    (['requête', 'sql', 'jointure', 'select', 'agrégat'], Icons.storage_outlined),
    (['réseau', 'tcp', 'ip', 'protocole', 'adress'], Icons.lan_outlined),
    (['lambda', 'stream', 'fonction', 'méthode'], Icons.functions),
    (['réflexion', 'introspect', 'annotation'], Icons.manage_search),
    (['définition', 'concept', 'introduction', 'principe'], Icons.lightbulb_outline),
  ];
  for (final (mots, icone) in regles) {
    if (mots.any(t.contains)) return icone;
  }
  const defaut = [Icons.bookmark_outline, Icons.layers_outlined, Icons.extension_outlined, Icons.auto_stories_outlined];
  return defaut[index % defaut.length];
}

// ---------------------------------------------------------------------------
// En-tête : titre, badges, actions
// ---------------------------------------------------------------------------
class _EnTeteFiche extends StatelessWidget {
  const _EnTeteFiche({
    required this.fiche,
    required this.versions,
    required this.indexVersion,
    required this.onVersion,
    required this.onRegenerer,
    required this.onTelecharger,
    required this.telechargement,
  });
  final Fiche fiche;
  final List<Fiche> versions;
  final int indexVersion;
  final void Function(int) onVersion;
  final VoidCallback? onRegenerer;
  final VoidCallback? onTelecharger;
  final bool telechargement;

  @override
  Widget build(BuildContext context) {
    final f = fiche.structuree!;
    Widget badge(IconData icone, String texte) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Couleurs.fond,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Couleurs.bordure),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icone, size: 15, color: Couleurs.primaire),
            const SizedBox(width: 6),
            Text(texte, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        );

    final actions = Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (versions.length > 1)
        Container(
          height: Mesures.hauteurBouton,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: Couleurs.bordure),
            borderRadius: BorderRadius.circular(Mesures.rayonBouton),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: indexVersion,
              borderRadius: BorderRadius.circular(12),
              icon: const Icon(Icons.history, size: 18),
              style: const TextStyle(fontSize: 14, color: Couleurs.texte, fontWeight: FontWeight.w600),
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
          ),
        ),
      OutlinedButton.icon(onPressed: onRegenerer, icon: const Icon(Icons.refresh, size: 18), label: const Text('Régénérer')),
      FilledButton.icon(
        onPressed: telechargement ? null : onTelecharger,
        icon: telechargement
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.picture_as_pdf_outlined, size: 18),
        label: Text(telechargement ? 'Préparation…' : 'Télécharger en PDF'),
      ),
    ]);

    return SectionCard(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('FICHE DE RÉVISION',
            style: Polices.titre(11.5, couleur: Couleurs.primaire).copyWith(letterSpacing: 1.6)),
        const SizedBox(height: 6),
        SelectableText(f.titre, style: Polices.titre(largeurContenu(context) < 600 ? 22 : 27, poids: FontWeight.w800)),
        if (f.sousTitre != null && f.sousTitre!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(f.sousTitre!, style: Polices.secondaire(taille: 15)),
        ],
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (fiche.matiere != null) badge(Icons.folder_outlined, fiche.matiere!),
          badge(Icons.schedule, '${f.minutesLecture} min de lecture'),
          badge(Icons.lightbulb_outline, '${f.notions.length} notions'),
          badge(Icons.event_outlined, dateFiche(fiche.date)),
        ]),
        const SizedBox(height: 18),
        actions,
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Blocs de contenu
// ---------------------------------------------------------------------------
class _Resume extends StatelessWidget {
  const _Resume({super.key, required this.texte});
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Couleurs.primaireClair,
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        border: Border.all(color: _indigoBordure),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.auto_awesome, color: Couleurs.primaire, size: 18),
          const SizedBox(width: 8),
          Text('RÉSUMÉ', style: Polices.titre(12, couleur: Couleurs.primaire).copyWith(letterSpacing: 1.4)),
        ]),
        const SizedBox(height: 12),
        SelectableText(texte,
            style: const TextStyle(fontSize: 18, height: 1.6, fontWeight: FontWeight.w500, color: Couleurs.texte)),
      ]),
    );
  }
}

/// Carte blanche avec un titre précédé d'une icône.
class _Bloc extends StatelessWidget {
  const _Bloc({super.key, required this.titre, required this.icone, required this.child, this.sousTitre, this.action});
  final String titre;
  final IconData icone;
  final String? sousTitre;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _IconeCarree(icone: icone),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titre, style: Polices.titre(16.5)),
              if (sousTitre != null) Text(sousTitre!, style: Polices.secondaire()),
            ]),
          ),
          ?action,
        ]),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }
}

class _IconeCarree extends StatelessWidget {
  const _IconeCarree({required this.icone});
  final IconData icone;

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: Couleurs.primaireClair, borderRadius: BorderRadius.circular(10)),
        child: Icon(icone, color: Couleurs.primaire, size: 20),
      );
}

class _CarteNotion extends StatelessWidget {
  const _CarteNotion({required this.notion, required this.onPage});
  final Notion notion;
  final void Function(int) onPage;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Couleurs.fond,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Couleurs.bordure),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(notion.terme, style: Polices.titre(14.5))),
          const SizedBox(width: 8),
          BadgePage(page: notion.page, onTap: onPage),
        ]),
        const SizedBox(height: 6),
        Text(notion.definition, style: const TextStyle(fontSize: 13.5, height: 1.5, color: Color(0xFF334155))),
      ]),
    );
  }
}

/// Section repliable : clic sur l'en-tête pour masquer ou afficher les points.
class _SectionRepliable extends StatefulWidget {
  const _SectionRepliable({super.key, required this.numero, required this.titre, required this.icone, required this.child});
  final int numero;
  final String titre;
  final IconData icone;
  final Widget child;

  @override
  State<_SectionRepliable> createState() => _SectionRepliableState();
}

class _SectionRepliableState extends State<_SectionRepliable> {
  bool _ouverte = true;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(Mesures.rayonCarte),
          onTap: () => setState(() => _ouverte = !_ouverte),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
            child: Row(children: [
              _IconeCarree(icone: widget.icone),
              const SizedBox(width: 12),
              Text('${widget.numero}.', style: Polices.titre(16.5, couleur: Couleurs.primaire)),
              const SizedBox(width: 6),
              Expanded(child: Text(widget.titre, style: Polices.titre(16.5))),
              AnimatedRotation(
                turns: _ouverte ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.expand_more, color: Couleurs.texteSecondaire),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _ouverte
              ? Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: widget.child)
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }
}

class _TableauComparatif extends StatelessWidget {
  const _TableauComparatif({required this.comparaison, required this.largeur});
  final Comparaison comparaison;
  final double largeur;

  @override
  Widget build(BuildContext context) {
    final c = comparaison;
    // au moins 150 px par colonne : défilement horizontal sur petit écran
    final largeurTable = math.max(largeur, c.colonnes.length * 150.0);
    Widget cellule(String texte, {bool entete = false, bool premiere = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Text(texte,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: entete ? Colors.white : Couleurs.texte,
                fontWeight: entete || premiere ? FontWeight.w700 : FontWeight.w400,
              )),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: Couleurs.bordure), borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: largeurTable,
            child: Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: Couleurs.primaire),
                  children: [for (final col in c.colonnes) cellule(col, entete: true)],
                ),
                for (var i = 0; i < c.lignes.length; i++)
                  TableRow(
                    decoration: BoxDecoration(color: i.isOdd ? Couleurs.fond : Colors.white),
                    children: [
                      for (var j = 0; j < c.colonnes.length; j++)
                        cellule(j < c.lignes[i].length ? c.lignes[i][j] : '', premiere: j == 0),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExempleCode extends StatelessWidget {
  const _ExempleCode({required this.exemple});
  final ExempleCode exemple;

  /// Langage du JSON -> langage connu de highlight (plsql n'existe pas : sql).
  String get _langage => switch (exemple.langage.toLowerCase()) {
        'sql' || 'plsql' || 'pl/sql' => 'sql',
        'java' => 'java',
        'python' => 'python',
        'dart' => 'dart',
        'json' => 'json',
        'javascript' || 'js' => 'javascript',
        _ => 'plaintext',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Map<String, TextStyle>.from(atomOneDarkTheme)
      ..['root'] = const TextStyle(color: Color(0xFFE2E8F0), backgroundColor: Colors.transparent);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        decoration: BoxDecoration(color: _codeFond, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 0),
            child: Row(children: [
              Text((exemple.langage.isEmpty ? 'code' : exemple.langage).toUpperCase(),
                  style: Polices.code(taille: 11.5, couleur: const Color(0xFF94A3B8))),
              const Spacer(),
              Builder(
                builder: (context) => TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFCBD5E1), minimumSize: const Size(40, 36)),
                  onPressed: () async {
                    final messager = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: exemple.code));
                    afficherMessageVia(messager, 'Code copié dans le presse-papiers');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copier'),
                ),
              ),
            ]),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: HighlightView(
              exemple.code,
              language: _langage,
              theme: theme,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              textStyle: Polices.code(taille: 13, couleur: const Color(0xFFE2E8F0)).copyWith(height: 1.55),
            ),
          ),
        ]),
      ),
      if (exemple.explication.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(exemple.explication, style: const TextStyle(fontSize: 14, height: 1.55)),
      ],
    ]);
  }
}

class _Encadre extends StatelessWidget {
  const _Encadre({
    super.key,
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.fond,
    required this.bordure,
    required this.elements,
  });
  final String titre;
  final IconData icone;
  final Color couleur;
  final Color fond;
  final Color bordure;
  final List<Widget> elements;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        border: Border.all(color: bordure),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icone, color: couleur, size: 22),
          const SizedBox(width: 10),
          Text(titre, style: Polices.titre(16.5, couleur: couleur)),
        ]),
        const SizedBox(height: 12),
        for (final e in elements)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 10),
                child: Icon(Icons.circle, size: 7, color: couleur),
              ),
              Expanded(child: e),
            ]),
          ),
      ]),
    );
  }
}

/// Carte de mini-quiz qui se retourne (rotation 3D) pour montrer la réponse.
class _CarteQuiz extends StatefulWidget {
  const _CarteQuiz({super.key, required this.numero, required this.question, required this.onPage});
  final int numero;
  final QuestionQuiz question;
  final void Function(int) onPage;

  @override
  State<_CarteQuiz> createState() => _CarteQuizState();
}

class _CarteQuizState extends State<_CarteQuiz> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _retourner() => _animation.status == AnimationStatus.completed || _animation.status == AnimationStatus.forward
      ? _animation.reverse()
      : _animation.forward();

  Widget _face({required bool dos}) {
    final q = widget.question;
    return Container(
      padding: const EdgeInsets.all(18),
      constraints: const BoxConstraints(minHeight: 150),
      decoration: BoxDecoration(
        color: dos ? Couleurs.primaire : Colors.white,
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        border: Border.all(color: dos ? Couleurs.primaire : Couleurs.bordure),
        boxShadow: ombreLegere,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(dos ? 'RÉPONSE' : 'QUESTION ${widget.numero}',
              style: Polices.titre(11.5, couleur: dos ? const Color(0xFFC7D2FE) : Couleurs.primaire)
                  .copyWith(letterSpacing: 1.3)),
          const Spacer(),
          Icon(dos ? Icons.check_circle_outline : Icons.touch_app_outlined,
              size: 18, color: dos ? Colors.white70 : Couleurs.texteSecondaire),
        ]),
        const SizedBox(height: 10),
        Text(dos ? q.reponse : q.question,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              fontWeight: dos ? FontWeight.w500 : FontWeight.w600,
              color: dos ? Colors.white : Couleurs.texte,
            )),
        const SizedBox(height: 10),
        if (dos && q.page != null)
          Material(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => widget.onPage(q.page!),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                child: Text('p. ${q.page}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            ),
          )
        else if (!dos)
          Text('Clique pour voir la réponse', style: Polices.secondaire(taille: 12)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _retourner,
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, _) {
            final angle = Curves.easeInOut.transform(_animation.value) * math.pi;
            final dos = angle > math.pi / 2;
            // les deux faces sont mises en page (maintainSize) : la carte
            // garde la hauteur de la plus grande pendant la rotation
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: Stack(children: [
                Visibility(visible: !dos, maintainSize: true, maintainAnimation: true, maintainState: true, child: _face(dos: false)),
                Positioned.fill(
                  child: Visibility(
                    visible: dos,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Transform(alignment: Alignment.center, transform: Matrix4.rotationY(math.pi), child: _face(dos: true)),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sommaire fixe (grand écran)
// ---------------------------------------------------------------------------
class _Sommaire extends StatelessWidget {
  const _Sommaire({required this.entrees, required this.onTap});
  final List<(String, String, IconData)> entrees;
  final void Function(String) onTap;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text('SOMMAIRE', style: Polices.titre(11.5, couleur: Couleurs.texteSecondaire).copyWith(letterSpacing: 1.4)),
        ),
        for (final (id, libelle, icone) in entrees)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => onTap(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(children: [
                Icon(icone, size: 16, color: Couleurs.primaire),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(libelle,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Garde son enfant visible en haut de l'écran pendant le défilement de la
/// page (équivalent de « position: sticky »), sans dépasser le bas du contenu.
/// AppShell fait défiler toute la page dans un SingleChildScrollView : on
/// écoute sa position et on décale l'enfant avec Transform.translate.
class _Collant extends StatefulWidget {
  const _Collant({required this.cleContenu, required this.child});
  final GlobalKey cleContenu;
  final Widget child;

  @override
  State<_Collant> createState() => _CollantState();
}

class _CollantState extends State<_Collant> {
  static const _marge = 16.0;
  final _cleEnfant = GlobalKey();
  ScrollPosition? _position;
  double? _origine; // ordonnée du haut de la colonne dans le contenu défilant
  double _decalage = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_auDefilement);
      _position = position?..addListener(_auDefilement);
    }
    _mesurerApresFrame();
  }

  @override
  void didUpdateWidget(_Collant ancien) {
    super.didUpdateWidget(ancien);
    _mesurerApresFrame();
  }

  @override
  void dispose() {
    _position?.removeListener(_auDefilement);
    super.dispose();
  }

  /// La position de la colonne n'est fiable qu'après la mise en page.
  void _mesurerApresFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _position == null) return;
        final moi = context.findRenderObject() as RenderBox?;
        final viewport = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
        if (moi == null || viewport == null || !moi.attached) return;
        _origine = moi.localToGlobal(Offset.zero, ancestor: viewport).dy + _position!.pixels;
        _auDefilement();
      });

  void _auDefilement() {
    final contenu = widget.cleContenu.currentContext?.findRenderObject() as RenderBox?;
    final enfant = _cleEnfant.currentContext?.findRenderObject() as RenderBox?;
    if (_origine == null || _position == null || contenu == null || enfant == null || !mounted) return;
    final maximum = math.max(0.0, contenu.size.height - enfant.size.height);
    final decalage = (_position!.pixels + _marge - _origine!).clamp(0.0, maximum);
    if ((decalage - _decalage).abs() > 0.5) setState(() => _decalage = decalage);
  }

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: Offset(0, _decalage), child: KeyedSubtree(key: _cleEnfant, child: widget.child));
}

// ---------------------------------------------------------------------------
// Animation pendant la génération
// ---------------------------------------------------------------------------
class GenerationFicheEnCours extends StatefulWidget {
  const GenerationFicheEnCours({super.key});

  @override
  State<GenerationFicheEnCours> createState() => _GenerationFicheEnCoursState();
}

class _GenerationFicheEnCoursState extends State<GenerationFicheEnCours> with SingleTickerProviderStateMixin {
  static const _etapes = [
    'Sélection des passages représentatifs (pkg_recherche)…',
    'Rédaction du résumé et des objectifs…',
    'Extraction des notions clés et de leurs pages…',
    'Construction des sections, pièges et mini-quiz…',
    'Validation du JSON (Pydantic puis schéma Oracle)…',
  ];
  late final _pulsation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);
  late final Timer _minuteur;
  int _etape = 0;

  @override
  void initState() {
    super.initState();
    _minuteur = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (mounted) setState(() => _etape = math.min(_etape + 1, _etapes.length - 1));
    });
  }

  @override
  void dispose() {
    _minuteur.cancel();
    _pulsation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.all(28),
      child: Column(children: [
        ScaleTransition(
          scale: Tween(begin: 0.9, end: 1.1).animate(CurvedAnimation(parent: _pulsation, curve: Curves.easeInOut)),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: const BoxDecoration(color: Couleurs.primaireClair, shape: BoxShape.circle),
            child: const Icon(Icons.auto_awesome, color: Couleurs.primaire, size: 30),
          ),
        ),
        const SizedBox(height: 16),
        Text('Génération de la fiche', style: Polices.titre(18)),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(_etapes[_etape], key: ValueKey(_etape), style: Polices.secondaire(taille: 14), textAlign: TextAlign.center),
        ),
        const SizedBox(height: 18),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: const SizedBox(width: 320, child: LinearProgressIndicator(minHeight: 6, backgroundColor: Couleurs.primaireClair)),
        ),
        const SizedBox(height: 24),
        const Squelette(hauteur: 90, rayon: 16),
        const SizedBox(height: 12),
        Row(children: const [
          Expanded(child: Squelette(hauteur: 70, rayon: 12)),
          SizedBox(width: 12),
          Expanded(child: Squelette(hauteur: 70, rayon: 12)),
          SizedBox(width: 12),
          Expanded(child: Squelette(hauteur: 70, rayon: 12)),
        ]),
      ]),
    );
  }
}
