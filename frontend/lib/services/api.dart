import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../models/modeles.dart';

/// Appels à l'API RevisIA (une méthode par route).
class Api {
  Api(this._dio);
  final Dio _dio;

  Future<dynamic> _get(String chemin, {Map<String, dynamic>? params}) async =>
      (await _dio.get(chemin, queryParameters: params)).data;

  Future<dynamic> _post(String chemin, [Object? corps]) async => (await _dio.post(chemin, data: corps)).data;

  // --- Système
  Future<Map<String, dynamic>> sante() async => Map<String, dynamic>.from(await _get('/health'));
  Future<Map<String, dynamic>> config() async => Map<String, dynamic>.from(await _get('/config'));

  // --- Authentification : renvoie (jeton, utilisateur)
  Future<(String, Utilisateur)> connexion(String email, String motDePasse) async {
    final j = await _post('/auth/connexion', {'email': email, 'mot_de_passe': motDePasse});
    return (j['access_token'] as String, Utilisateur.fromJson(j['utilisateur']));
  }

  Future<(String, Utilisateur)> inscription(String nom, String email, String motDePasse) async {
    final j = await _post('/auth/inscription', {'nom': nom, 'email': email, 'mot_de_passe': motDePasse});
    return (j['access_token'] as String, Utilisateur.fromJson(j['utilisateur']));
  }

  // --- Tableau de bord, matières, documents
  Future<TableauBord> tableauBord() async => TableauBord.fromJson(await _get('/stats/tableau-bord'));

  Future<List<Matiere>> matieres() async =>
      (await _get('/matieres') as List).map((m) => Matiere.fromJson(m)).toList();

  Future<Matiere> creerMatiere(String nom, String couleur) async =>
      Matiere.fromJson(await _post('/matieres', {'nom': nom, 'couleur': couleur}));

  Future<void> supprimerMatiere(int id) => _dio.delete('/matieres/$id');

  Future<List<Document>> documents({int? matiereId}) async =>
      (await _get('/documents', params: matiereId == null ? null : {'matiere_id': matiereId}) as List)
          .map((d) => Document.fromJson(d))
          .toList();

  Future<Document> document(int id) async => Document.fromJson(await _get('/documents/$id'));

  Future<void> supprimerDocument(int id) => _dio.delete('/documents/$id');

  Future<List<Passage>> passages(int documentId) async =>
      (await _get('/documents/$documentId/passages') as List).map((p) => Passage.fromJson(p)).toList();

  Future<List<Fiche>> fiches(int documentId) async =>
      (await _get('/documents/$documentId/fiches') as List).map((f) => Fiche.fromJson(f)).toList();

  Future<List<Map<String, dynamic>>> qcmDuDocument(int documentId) async =>
      List<Map<String, dynamic>>.from(await _get('/documents/$documentId/qcm'));

  /// Crée le document et l'indexe ; onProgress reçoit la progression de l'envoi (0..1).
  Future<Map<String, dynamic>> importer(int matiereId, String nom, List<int> octets,
      {void Function(double)? onProgress}) async {
    final formulaire = FormData.fromMap({
      'matiere_id': '$matiereId',
      'fichier': MultipartFile.fromBytes(octets, filename: nom),
    });
    final r = await _dio.post('/documents/importer',
        data: formulaire, onSendProgress: (envoye, total) => onProgress?.call(total > 0 ? envoye / total : 0));
    return Map<String, dynamic>.from(r.data);
  }

  // --- Génération
  Future<Fiche> genererFiche(int documentId) async => Fiche.fromJson(await _post('/documents/$documentId/fiche'));

  /// PDF de la fiche : octets et nom de fichier (en-tête Content-Disposition).
  Future<(List<int>, String)> pdfFiche(int ficheId) async {
    final r = await _dio.get<List<int>>('/fiches/$ficheId/pdf',
        options: Options(responseType: ResponseType.bytes, receiveTimeout: const Duration(seconds: 120)));
    final disposition = r.headers.value('content-disposition') ?? '';
    final nom = RegExp(r'filename="([^"]+)"').firstMatch(disposition)?.group(1) ?? 'Fiche_$ficheId.pdf';
    return (r.data ?? <int>[], nom);
  }

  Future<Map<String, dynamic>> genererQcm(int documentId, int nb, String difficulte) async =>
      Map<String, dynamic>.from(
          await _post('/documents/$documentId/qcm', {'nb_questions': nb, 'difficulte': difficulte}));

  Future<(String, List<Passage>)> expliquer(int documentId, String question) async {
    final j = await _post('/documents/$documentId/expliquer', {'question': question});
    return (j['reponse'] as String, (j['passages'] as List).map((p) => Passage.fromJson(p)).toList());
  }

  // --- QCM
  Future<List<Map<String, dynamic>>> listeQcm() async => List<Map<String, dynamic>>.from(await _get('/qcm'));
  Future<QcmPublic> qcm(int id) async => QcmPublic.fromJson(await _get('/qcm/$id'));
  Future<int> demarrerTentative(int qcmId) async => (await _post('/qcm/$qcmId/tentatives'))['tentative_id'] as int;
  Future<void> repondre(int tentativeId, int questionId, int choixId) =>
      _post('/tentatives/$tentativeId/reponses', {'question_id': questionId, 'choix_id': choixId});
  Future<ResultatTentative> terminer(int tentativeId) async =>
      ResultatTentative.fromJson(await _post('/tentatives/$tentativeId/terminer'));

  // --- Révision
  Future<List<Carte>> cartesDuJour() async =>
      (await _get('/revision/aujourdhui') as List).map((c) => Carte.fromJson(c)).toList();
  Future<void> noterCarte(int carteId, int qualite) => _post('/revision/cartes/$carteId', {'qualite': qualite});

  // --- Administration et paramètres
  Future<Map<String, dynamic>> resumeBase() async => Map<String, dynamic>.from(await _get('/admin/resume'));
  Future<List<Map<String, dynamic>>> tables() async => List<Map<String, dynamic>>.from(await _get('/admin/tables'));
  Future<List<Map<String, dynamic>>> objets() async => List<Map<String, dynamic>>.from(await _get('/admin/objets'));
  Future<List<Map<String, dynamic>>> journal() async =>
      List<Map<String, dynamic>>.from(await _get('/admin/journal', params: {'nb': 20}));
  Future<List<Parametre>> parametres() async =>
      (await _get('/parametres') as List).map((p) => Parametre.fromJson(p)).toList();
  Future<void> enregistrerParametres(Map<String, String> valeurs) =>
      _dio.put('/parametres', data: {'valeurs': valeurs});
}

final apiProvider = Provider<Api>((ref) => Api(ref.watch(dioProvider)));

// --- Données partagées entre écrans (rechargées avec ref.invalidate)
final configProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(apiProvider).config());
final santeProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(apiProvider).sante());
final tableauBordProvider = FutureProvider<TableauBord>((ref) => ref.watch(apiProvider).tableauBord());
final matieresProvider = FutureProvider<List<Matiere>>((ref) => ref.watch(apiProvider).matieres());
final documentsProvider = FutureProvider<List<Document>>((ref) => ref.watch(apiProvider).documents());
final documentProvider = FutureProvider.family<Document, int>((ref, id) => ref.watch(apiProvider).document(id));
final fichesProvider = FutureProvider.family<List<Fiche>, int>((ref, id) => ref.watch(apiProvider).fiches(id));
final passagesProvider = FutureProvider.family<List<Passage>, int>((ref, id) => ref.watch(apiProvider).passages(id));
final qcmDocumentProvider =
    FutureProvider.family<List<Map<String, dynamic>>, int>((ref, id) => ref.watch(apiProvider).qcmDuDocument(id));
final listeQcmProvider = FutureProvider<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).listeQcm());
final cartesDuJourProvider = FutureProvider<List<Carte>>((ref) => ref.watch(apiProvider).cartesDuJour());
final resumeBaseProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(apiProvider).resumeBase());
final tablesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).tables());
final objetsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).objets());
final journalProvider = FutureProvider<List<Map<String, dynamic>>>((ref) => ref.watch(apiProvider).journal());
final parametresProvider = FutureProvider<List<Parametre>>((ref) => ref.watch(apiProvider).parametres());

/// Dernier document ouvert (entrée « Document ouvert » de la barre latérale).
class DernierDocument extends Notifier<int?> {
  @override
  int? build() => null;
  void definir(int id) => state = id;
}

final dernierDocumentProvider = NotifierProvider<DernierDocument, int?>(DernierDocument.new);

/// Recharge tout ce qui dépend des données d'apprentissage.
void rafraichirApprentissage(WidgetRef ref) {
  ref.invalidate(tableauBordProvider);
  ref.invalidate(matieresProvider);
  ref.invalidate(documentsProvider);
  ref.invalidate(listeQcmProvider);
  ref.invalidate(cartesDuJourProvider);
}
