import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/theme.dart';

/// Marge autour du contenu des pages (AppShell).
double margeContenu(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= Mesures.pointDeRupture ? 28 : 16;

/// Largeur disponible pour le contenu d'une page, calculée comme AppShell :
/// écran − barre latérale − marges, au plus 1280 px.
/// Remplace LayoutBuilder dans les pages : sous Flutter 3.50, un LayoutBuilder
/// placé dans le SingleChildScrollView de AppShell déclenche, au survol d'un
/// bouton, l'assertion rendering/object.dart:2685
/// (_debugRelayoutBoundaryAlreadyMarkedNeedsLayout) puis une cascade
/// d'erreurs (« Each child must be laid out exactly once »…).
double largeurContenu(BuildContext context) {
  final ecran = MediaQuery.sizeOf(context).width;
  final barre = ecran >= Mesures.pointDeRupture ? Mesures.largeurBarreLaterale + 1 : 0;
  final largeur = ecran - barre - 2 * margeContenu(context);
  return (largeur > 1280 ? 1280.0 : largeur).floorToDouble().clamp(0, double.infinity);
}

/// Couleur #RRGGBB venant de la base (MATIERE.COULEUR).
Color couleurHex(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.tryParse('FF$h', radix: 16) ?? 0xFF4F46E5);
}

String dateCourte(DateTime? d) {
  if (d == null) return '—';
  final j = DateTime.now().difference(d).inDays;
  if (j <= 0) return "aujourd'hui";
  if (j == 1) return 'hier';
  if (j < 30) return 'il y a $j j';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Carte blanche à bordure fine (rayon 16, ombre très légère).
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.titre, this.sousTitre, this.action, required this.child, this.padding});
  final String? titre;
  final String? sousTitre;
  final Widget? action;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Couleurs.surface,
        borderRadius: BorderRadius.circular(Mesures.rayonCarte),
        border: Border.all(color: Couleurs.bordure),
        boxShadow: ombreLegere,
      ),
      padding: padding ?? const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (titre != null) ...[
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titre!, style: Polices.titre(16, poids: FontWeight.w600)),
                  if (sousTitre != null) ...[
                    const SizedBox(height: 2),
                    Text(sousTitre!, style: Polices.secondaire()),
                  ],
                ]),
              ),
              ?action,
            ]),
            const SizedBox(height: 16),
          ],
          child,
        ],
      ),
    );
  }
}

/// Chiffre clé du tableau de bord.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.titre,
    required this.valeur,
    required this.icone,
    this.detail,
    this.couleur = Couleurs.primaire,
    this.visuel,
  });
  final String titre;
  final String valeur;
  final IconData icone;
  final String? detail;
  final Color couleur;
  final Widget? visuel;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: couleur.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                child: Icon(icone, size: 18, color: couleur),
              ),
              const SizedBox(width: 10),
              Flexible(child: Text(titre, style: Polices.secondaire(), overflow: TextOverflow.ellipsis)),
            ]),
            const SizedBox(height: 14),
            Text(valeur, style: Polices.titre(28)),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(detail!, style: Polices.secondaire(taille: 12)),
            ],
          ]),
        ),
        ?visuel,
      ]),
    );
  }
}

/// Badge en pilule pour un statut (document, matière, réponse...).
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.statut, {super.key, this.libelle});
  final String statut;
  final String? libelle;

  static const _styles = {
    'INDEXE': (Couleurs.succes, Couleurs.succesClair, 'Indexé'),
    'EN_ATTENTE': (Couleurs.alerte, Couleurs.alerteClair, 'En attente'),
    'ERREUR': (Couleurs.erreur, Couleurs.erreurClair, 'Erreur'),
    'EN_COURS': (Couleurs.primaire, Couleurs.primaireClair, 'En cours'),
    'NOUVELLE': (Couleurs.texteSecondaire, Couleurs.neutreClair, 'Nouvelle'),
    'A_REVOIR': (Couleurs.alerte, Couleurs.alerteClair, 'À revoir'),
    'ARCHIVEE': (Couleurs.texteSecondaire, Couleurs.neutreClair, 'Archivée'),
    'TERMINEE': (Couleurs.succes, Couleurs.succesClair, 'Terminée'),
    'VALID': (Couleurs.succes, Couleurs.succesClair, 'VALID'),
    'INVALID': (Couleurs.erreur, Couleurs.erreurClair, 'INVALID'),
    'JUSTE': (Couleurs.succes, Couleurs.succesClair, 'Juste'),
    'FAUX': (Couleurs.erreur, Couleurs.erreurClair, 'Faux'),
    'PAGE': (Couleurs.primaire, Couleurs.primaireClair, 'Page'),
  };

  @override
  Widget build(BuildContext context) {
    final (texte, fond, defaut) = _styles[statut] ?? (Couleurs.texteSecondaire, Couleurs.neutreClair, statut);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(999)),
      child: Text(libelle ?? defaut,
          style: TextStyle(color: texte, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// Onglets segmentés (Fiche / QCM / Expliquer, Tables / Objets / Journal).
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({super.key, required this.onglets, required this.index, required this.onChanged});
  final List<String> onglets;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Couleurs.neutreClair, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < onglets.length; i++)
          GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: i == index ? Couleurs.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                boxShadow: i == index ? ombreLegere : null,
              ),
              child: Text(onglets[i],
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: i == index ? Couleurs.texte : Couleurs.texteSecondaire,
                  )),
            ),
          ),
      ]),
    );
  }
}

/// Tableau dans une carte, avec en-têtes gris.
class DataTableCard extends StatelessWidget {
  const DataTableCard({super.key, this.titre, required this.colonnes, required this.lignes, this.action});
  final String? titre;
  final List<String> colonnes;
  final List<DataRow> lignes;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      titre: titre,
      action: action,
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Builder(
        builder: (context) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            // carte : 2 × (4 de marge + 1 de bordure), plus une marge d'arrondi
            constraints: BoxConstraints(minWidth: largeurContenu(context) - 12),
            child: DataTable(
              headingRowHeight: 40,
              dataRowMinHeight: 52,
              dataRowMaxHeight: 60,
              horizontalMargin: 16,
              headingTextStyle: Polices.secondaire(taille: 12).copyWith(fontWeight: FontWeight.w600),
              dividerThickness: 1,
              columns: [for (final c in colonnes) DataColumn(label: Text(c))],
              rows: lignes,
            ),
          ),
        ),
      ),
    );
  }
}

/// État vide, avec une action pour en sortir.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icone, required this.titre, required this.message, this.action});
  final IconData icone;
  final String titre;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(color: Couleurs.primaireClair, shape: BoxShape.circle),
            child: Icon(icone, color: Couleurs.primaire, size: 28),
          ),
          const SizedBox(height: 16),
          Text(titre, style: Polices.titre(17, poids: FontWeight.w600), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Text(message, style: Polices.secondaire(taille: 14), textAlign: TextAlign.center),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      ),
    );
  }
}

/// Erreur avec bouton Réessayer.
class ErreurVue extends StatelessWidget {
  const ErreurVue({super.key, required this.erreur, required this.onReessayer});
  final Object erreur;
  final VoidCallback onReessayer;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icone: Icons.error_outline,
      titre: 'Une erreur est survenue',
      message: messageErreur(erreur),
      action: OutlinedButton.icon(onPressed: onReessayer, icon: const Icon(Icons.refresh), label: const Text('Réessayer')),
    );
  }
}

/// Squelettes gris affichés pendant le chargement.
class Squelette extends StatelessWidget {
  const Squelette({super.key, this.hauteur = 16, this.largeur, this.rayon = 8});
  final double hauteur;
  final double? largeur;
  final double rayon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: hauteur,
      width: largeur,
      decoration: BoxDecoration(color: const Color(0xFFE9ECF1), borderRadius: BorderRadius.circular(rayon)),
    );
  }
}

class SqueletteEcran extends StatelessWidget {
  const SqueletteEcran({super.key, this.cartes = 4});
  final int cartes;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Squelette(hauteur: 28, largeur: 260),
      const SizedBox(height: 24),
      Wrap(spacing: 16, runSpacing: 16, children: [
        for (var i = 0; i < cartes; i++) const Squelette(hauteur: 120, largeur: 240, rayon: 16),
      ]),
      const SizedBox(height: 24),
      const Squelette(hauteur: 260, rayon: 16),
    ]);
  }
}

/// Gère les trois états d'une donnée asynchrone : chargement, erreur, données.
class AsyncVue<T> extends ConsumerWidget {
  const AsyncVue({super.key, required this.valeur, required this.donnees, required this.onReessayer, this.chargement});
  final AsyncValue<T> valeur;
  final Widget Function(T) donnees;
  final VoidCallback onReessayer;
  final Widget? chargement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return valeur.when(
      data: donnees,
      loading: () => chargement ?? const SqueletteEcran(),
      error: (e, _) => ErreurVue(erreur: e, onReessayer: onReessayer),
    );
  }
}

/// En-tête d'écran : titre, sous-titre, actions à droite.
class EnTete extends StatelessWidget {
  const EnTete({super.key, required this.titre, this.sousTitre, this.actions = const []});
  final String titre;
  final String? sousTitre;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 12,
        spacing: 12,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(titre, style: Polices.titre(24)),
            if (sousTitre != null) ...[
              const SizedBox(height: 4),
              Text(sousTitre!, style: Polices.secondaire(taille: 14)),
            ],
          ]),
          if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}

/// Barre de progression arrondie (score par matière, révision).
class BarreProgression extends StatelessWidget {
  const BarreProgression({super.key, required this.valeur, this.couleur = Couleurs.primaire, this.hauteur = 8});
  final double valeur;
  final Color couleur;
  final double hauteur;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        value: valeur.clamp(0, 1),
        minHeight: hauteur,
        backgroundColor: Couleurs.neutreClair,
        valueColor: AlwaysStoppedAnimation(couleur),
      ),
    );
  }
}

void afficherMessage(BuildContext context, String message, {bool erreur = false}) =>
    afficherMessageVia(ScaffoldMessenger.of(context), message, erreur: erreur);

/// Variante à utiliser après un await : le ScaffoldMessenger est récupéré
/// avant l'await, pour ne pas relire un BuildContext peut-être démonté.
void afficherMessageVia(ScaffoldMessengerState messager, String message, {bool erreur = false}) {
  messager.showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: erreur ? Couleurs.erreur : Couleurs.texte,
  ));
}
