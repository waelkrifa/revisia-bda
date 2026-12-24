import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../models/modeles.dart';
import '../services/api.dart';
import '../widgets/communs.dart';

/// Paramètres (table PARAMETRE). Modification réservée au rôle ADMIN :
/// vérifiée par l'API et par pkg_admin.modifier_parametre (ORA-20050).
class ParametresScreen extends ConsumerWidget {
  const ParametresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const EnTete(titre: 'Paramètres', sousTitre: 'Réglages de la génération et de la révision, stockés dans Oracle.'),
      AsyncVue<List<Parametre>>(
        valeur: ref.watch(parametresProvider),
        onReessayer: () => ref.invalidate(parametresProvider),
        donnees: (p) => _Formulaire(key: ValueKey(p.map((x) => x.valeur).join('|')), parametres: p),
      ),
    ]);
  }
}

class _Formulaire extends ConsumerStatefulWidget {
  const _Formulaire({super.key, required this.parametres});
  final List<Parametre> parametres;

  @override
  ConsumerState<_Formulaire> createState() => _FormulaireState();
}

class _FormulaireState extends ConsumerState<_Formulaire> {
  late Map<String, String> _valeurs;
  late final TextEditingController _modele;
  late final TextEditingController _taille;
  late final TextEditingController _questions;
  bool _envoi = false;

  Map<String, String> get _initiales => {for (final p in widget.parametres) p.cle: p.valeur};

  @override
  void initState() {
    super.initState();
    _valeurs = Map.of(_initiales);
    _modele = TextEditingController(text: _valeurs['modele']);
    _taille = TextEditingController(text: _valeurs['taille_passage']);
    _questions = TextEditingController(text: _valeurs['questions_par_qcm']);
  }

  @override
  void dispose() {
    _modele.dispose();
    _taille.dispose();
    _questions.dispose();
    super.dispose();
  }

  void _annuler() => setState(() {
        _valeurs = Map.of(_initiales);
        _modele.text = _valeurs['modele'] ?? '';
        _taille.text = _valeurs['taille_passage'] ?? '';
        _questions.text = _valeurs['questions_par_qcm'] ?? '';
      });

  Future<void> _enregistrer() async {
    _valeurs['modele'] = _modele.text.trim();
    _valeurs['taille_passage'] = _taille.text.trim();
    _valeurs['questions_par_qcm'] = _questions.text.trim();
    final modifies = {
      for (final e in _valeurs.entries)
        if (_initiales[e.key] != e.value) e.key: e.value,
    };
    if (modifies.isEmpty) {
      afficherMessage(context, 'Aucune modification');
      return;
    }
    final messager = ScaffoldMessenger.of(context);
    setState(() => _envoi = true);
    try {
      await ref.read(apiProvider).enregistrerParametres(modifies);
      if (!context.mounted) return;
      ref.invalidate(parametresProvider);
      ref.invalidate(journalProvider);
      afficherMessageVia(messager, '${modifies.length} paramètre(s) enregistré(s) et tracé(s) dans JOURNAL_AUDIT');
    } catch (e) {
      if (!context.mounted) return;
      afficherMessageVia(messager, messageErreur(e), erreur: true);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  String _description(String cle) =>
      widget.parametres.firstWhere((p) => p.cle == cle, orElse: () => Parametre.fromJson({'cle': cle, 'valeur': ''})).description;

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(sessionProvider).utilisateur?.estAdmin ?? false;
    final modeDemo = ref.watch(configProvider).whenOrNull(data: (c) => c['mode_demo'] == true) ?? false;
    Widget champ(String libelle, String cle, Widget saisie) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Builder(builder: (context) {
            final texte = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(libelle, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(_description(cle), style: Polices.secondaire(taille: 12)),
            ]);
            // carte : 2 × (20 de marge + 1 de bordure)
            if (largeurContenu(context) - 42 < 600) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [texte, const SizedBox(height: 8), saisie]);
            return Row(children: [Expanded(child: texte), const SizedBox(width: 24), SizedBox(width: 300, child: saisie)]);
          }),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!admin)
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Couleurs.primaireClair, borderRadius: BorderRadius.circular(12)),
          child: const Row(children: [
            Icon(Icons.lock_outline, color: Couleurs.primaire, size: 18),
            SizedBox(width: 10),
            Expanded(child: Text('Lecture seule : seul un administrateur (admin@revisia.tn) peut modifier ces paramètres.')),
          ]),
        ),
      SectionCard(
        titre: 'Intelligence artificielle',
        sousTitre: modeDemo ? 'Mode démo actif : LLM_API_KEY est vide dans le .env' : 'Modèle de langage compatible OpenAI',
        child: Column(children: [
          champ(
            'Fournisseur',
            'fournisseur_ia',
            DropdownButtonFormField<String>(
              initialValue: ['Groq', 'Ollama', 'Factice'].contains(_valeurs['fournisseur_ia']) ? _valeurs['fournisseur_ia'] : 'Groq',
              items: const [
                DropdownMenuItem(value: 'Groq', child: Text('Groq')),
                DropdownMenuItem(value: 'Ollama', child: Text('Ollama (local)')),
                DropdownMenuItem(value: 'Factice', child: Text('Factice (démo)')),
              ],
              onChanged: admin ? (v) => setState(() => _valeurs['fournisseur_ia'] = v ?? 'Groq') : null,
            ),
          ),
          champ('Modèle', 'modele', TextField(controller: _modele, enabled: admin)),
          champ('Taille des passages', 'taille_passage',
              TextField(controller: _taille, enabled: admin, keyboardType: TextInputType.number, decoration: const InputDecoration(suffixText: 'caractères'))),
          champ('Questions par QCM', 'questions_par_qcm',
              TextField(controller: _questions, enabled: admin, keyboardType: TextInputType.number)),
        ]),
      ),
      const SizedBox(height: 16),
      SectionCard(
        titre: 'Révision',
        child: Column(children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _valeurs['cartes_depuis_erreurs'] == '1',
            onChanged: admin ? (v) => setState(() => _valeurs['cartes_depuis_erreurs'] = v == true ? '1' : '0') : null,
            title: const Text('Créer des cartes depuis les erreurs de QCM'),
            subtitle: Text(_description('cartes_depuis_erreurs')),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _valeurs['rappel_quotidien'] == '1',
            onChanged: admin ? (v) => setState(() => _valeurs['rappel_quotidien'] = v == true ? '1' : '0') : null,
            title: const Text('Rappel quotidien des cartes dues'),
            subtitle: Text(_description('rappel_quotidien')),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        OutlinedButton(onPressed: admin && !_envoi ? _annuler : null, child: const Text('Annuler')),
        const SizedBox(width: 10),
        FilledButton(onPressed: admin && !_envoi ? _enregistrer : null, child: Text(_envoi ? 'Enregistrement…' : 'Enregistrer')),
      ]),
    ]);
  }
}
