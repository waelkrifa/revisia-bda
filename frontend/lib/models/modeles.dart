/// Modèles des réponses de l'API (clés en minuscules, comme les vues Oracle).
library;

double? _double(dynamic v) => v == null ? null : (v as num).toDouble();
int _int(dynamic v) => v == null ? 0 : (v as num).toInt();
DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString());

class Utilisateur {
  const Utilisateur({required this.id, required this.nom, required this.email, required this.role});
  final int id;
  final String nom;
  final String email;
  final String role;
  bool get estAdmin => role == 'ADMIN';

  factory Utilisateur.fromJson(Map<String, dynamic> j) =>
      Utilisateur(id: _int(j['id']), nom: j['nom'], email: j['email'], role: j['role']);

  String get initiales {
    final mots = nom.trim().split(RegExp(r'\s+'));
    return mots.take(2).map((m) => m.isEmpty ? '' : m[0].toUpperCase()).join();
  }
}

class Matiere {
  Matiere.fromJson(Map<String, dynamic> j)
      : id = _int(j['matiere_id']),
        nom = j['matiere'],
        couleur = j['couleur'] ?? '#4F46E5',
        nbDocuments = _int(j['nb_documents']),
        nbDocumentsIndexes = _int(j['nb_documents_indexes']),
        nbQcm = _int(j['nb_qcm']),
        nbTentatives = _int(j['nb_tentatives']),
        scoreMoyen = _double(j['score_moyen']),
        cartesDues = _int(j['cartes_dues']),
        derniereActivite = _date(j['derniere_activite']),
        statut = j['statut'] ?? 'NOUVELLE';
  final int id;
  final String nom;
  final String couleur;
  final int nbDocuments;
  final int nbDocumentsIndexes;
  final int nbQcm;
  final int nbTentatives;
  final double? scoreMoyen;
  final int cartesDues;
  final DateTime? derniereActivite;
  final String statut;
}

class Document {
  Document.fromJson(Map<String, dynamic> j)
      : id = _int(j['document_id']),
        matiereId = _int(j['matiere_id']),
        matiere = j['matiere'] ?? '',
        couleur = j['couleur'] ?? '#4F46E5',
        titre = j['titre'],
        typeSource = j['type_source'] ?? '',
        nbPages = j['nb_pages'] == null ? null : _int(j['nb_pages']),
        statut = j['statut'],
        dateImport = _date(j['date_import']),
        nbPassages = _int(j['nb_passages']),
        nbFiches = _int(j['nb_fiches']),
        nbQcm = _int(j['nb_qcm']);
  final int id;
  final int matiereId;
  final String matiere;
  final String couleur;
  final String titre;
  final String typeSource;
  final int? nbPages;
  final String statut;
  final DateTime? dateImport;
  final int nbPassages;
  final int nbFiches;
  final int nbQcm;
}

class Passage {
  Passage.fromJson(Map<String, dynamic> j)
      : id = _int(j['chunk_id']),
        page = _int(j['num_page']),
        contenu = j['contenu'] ?? '',
        similarite = _double(j['similarite']);
  final int id;
  final int page;
  final String contenu;
  final double? similarite;
}

class Fiche {
  Fiche.fromJson(Map<String, dynamic> j)
      : id = _int(j['fiche_id']),
        titre = j['titre'],
        contenu = j['contenu'],
        date = _date(j['date_generation']),
        matiere = j['matiere'],
        structuree = j['contenu_json'] == null ? null : FicheStructuree.fromJson(j['contenu_json']),
        passages = ((j['passages'] as List?) ?? []).map((p) => Passage.fromJson(p)).toList();
  final int id;
  final String titre;
  final String contenu;
  final DateTime? date;
  final String? matiere;

  /// Contenu JSON (FICHE.CONTENU_JSON) ; null pour une ancienne fiche Markdown.
  final FicheStructuree? structuree;
  final List<Passage> passages;
}

// --- Fiche structurée (même format que FicheStructuree côté API) -------------
List<T> _liste<T>(dynamic v, T Function(Map<String, dynamic>) f) =>
    ((v as List?) ?? []).map((e) => f(Map<String, dynamic>.from(e))).toList();
List<String> _textes(dynamic v) => ((v as List?) ?? []).map((e) => e.toString()).toList();
int? _intNul(dynamic v) => v == null ? null : (v as num).toInt();

/// Texte accompagné de sa page source (point de section, piège).
class ElementCite {
  ElementCite.fromJson(Map<String, dynamic> j)
      : texte = j['texte'] ?? '',
        page = _int(j['page']);
  final String texte;
  final int page;
}

class Notion {
  Notion.fromJson(Map<String, dynamic> j)
      : terme = j['terme'] ?? '',
        definition = j['definition'] ?? '',
        page = _int(j['page']);
  final String terme;
  final String definition;
  final int page;
}

class SectionFiche {
  SectionFiche.fromJson(Map<String, dynamic> j)
      : titre = j['titre'] ?? '',
        points = _liste(j['points'], ElementCite.fromJson);
  final String titre;
  final List<ElementCite> points;
}

class Comparaison {
  Comparaison.fromJson(Map<String, dynamic> j)
      : titre = j['titre'] ?? '',
        colonnes = _textes(j['colonnes']),
        lignes = ((j['lignes'] as List?) ?? []).map(_textes).toList(),
        page = _intNul(j['page']);
  final String titre;
  final List<String> colonnes;
  final List<List<String>> lignes;
  final int? page;
}

class ExempleCode {
  ExempleCode.fromJson(Map<String, dynamic> j)
      : titre = j['titre'] ?? '',
        langage = j['langage'] ?? '',
        code = j['code'] ?? '',
        explication = j['explication'] ?? '',
        page = _intNul(j['page']);
  final String titre;
  final String langage;
  final String code;
  final String explication;
  final int? page;
}

class QuestionQuiz {
  QuestionQuiz.fromJson(Map<String, dynamic> j)
      : question = j['question'] ?? '',
        reponse = j['reponse'] ?? '',
        page = _intNul(j['page']);
  final String question;
  final String reponse;
  final int? page;
}

class FicheStructuree {
  FicheStructuree.fromJson(Map<String, dynamic> j)
      : titre = j['titre'] ?? '',
        sousTitre = j['sous_titre'],
        resume = j['resume'] ?? '',
        objectifs = _textes(j['objectifs']),
        notions = _liste(j['notions'], Notion.fromJson),
        sections = _liste(j['sections'], SectionFiche.fromJson),
        comparaison = j['comparaison'] == null ? null : Comparaison.fromJson(Map<String, dynamic>.from(j['comparaison'])),
        exemple = j['exemple'] == null ? null : ExempleCode.fromJson(Map<String, dynamic>.from(j['exemple'])),
        pieges = _liste(j['pieges'], ElementCite.fromJson),
        aRetenir = _textes(j['a_retenir']),
        miniQuiz = _liste(j['mini_quiz'], QuestionQuiz.fromJson);
  final String titre;
  final String? sousTitre;
  final String resume;
  final List<String> objectifs;
  final List<Notion> notions;
  final List<SectionFiche> sections;
  final Comparaison? comparaison;
  final ExempleCode? exemple;
  final List<ElementCite> pieges;
  final List<String> aRetenir;
  final List<QuestionQuiz> miniQuiz;

  /// Minutes de lecture à 200 mots par minute (même calcul que le PDF).
  int get minutesLecture {
    final textes = <String>[
      resume, ...objectifs, ...aRetenir,
      for (final n in notions) '${n.terme} ${n.definition}',
      for (final s in sections) ...s.points.map((p) => p.texte),
      ...pieges.map((p) => p.texte),
      for (final q in miniQuiz) '${q.question} ${q.reponse}',
      if (exemple != null) ...[exemple!.code, exemple!.explication],
      if (comparaison != null) ...comparaison!.lignes.map((l) => l.join(' ')),
    ];
    final mots = textes.fold<int>(0, (n, t) => n + t.split(RegExp(r'\s+')).where((m) => m.isNotEmpty).length);
    return (mots / 200).round().clamp(1, 999);
  }
}

class JourActivite {
  JourActivite.fromJson(Map<String, dynamic> j)
      : jour = DateTime.parse(j['jour']),
        nbCartes = _int(j['nb_cartes']);
  final DateTime jour;
  final int nbCartes;
}

class TableauBord {
  TableauBord.fromJson(Map<String, dynamic> j)
      : nbDocumentsIndexes = _int(j['nb_documents_indexes']),
        nbQcmPasses = _int(j['nb_qcm_passes']),
        tauxReussite = _double(j['taux_reussite']),
        serieJours = _int(j['serie_jours']),
        cartesDues = _int(j['cartes_dues']),
        nbCartes = _int(j['nb_cartes']),
        activite = (j['activite_7j'] as List).map((a) => JourActivite.fromJson(a)).toList(),
        matieres = (j['matieres'] as List).map((m) => Matiere.fromJson(m)).toList(),
        dernierDocument = j['dernier_document'] == null ? null : Document.fromJson(j['dernier_document']),
        derniereTentative = j['derniere_tentative'] as Map<String, dynamic>?;
  final int nbDocumentsIndexes;
  final int nbQcmPasses;
  final double? tauxReussite;
  final int serieJours;
  final int cartesDues;
  final int nbCartes;
  final List<JourActivite> activite;
  final List<Matiere> matieres;
  final Document? dernierDocument;
  final Map<String, dynamic>? derniereTentative;
}

class Choix {
  Choix.fromJson(Map<String, dynamic> j)
      : id = _int(j['choix_id']),
        lettre = j['lettre'],
        libelle = j['libelle'];
  final int id;
  final String lettre;
  final String libelle;
}

class Question {
  Question.fromJson(Map<String, dynamic> j)
      : id = _int(j['question_id']),
        numero = _int(j['numero']),
        enonce = j['enonce'],
        choix = (j['choix'] as List).map((c) => Choix.fromJson(c)).toList();
  final int id;
  final int numero;
  final String enonce;
  final List<Choix> choix;
}

class QcmPublic {
  QcmPublic.fromJson(Map<String, dynamic> j)
      : id = _int(j['qcm_id']),
        documentId = _int(j['document_id']),
        document = j['document'] ?? '',
        matiere = j['matiere'] ?? '',
        titre = j['titre'],
        difficulte = j['difficulte'] ?? '',
        questions = (j['questions'] as List).map((q) => Question.fromJson(q)).toList();
  final int id;
  final int documentId;
  final String document;
  final String matiere;
  final String titre;
  final String difficulte;
  final List<Question> questions;
}

class Correction {
  Correction.fromJson(Map<String, dynamic> j)
      : numero = _int(j['numero']),
        enonce = j['enonce'],
        explication = j['explication'],
        choixDonne = j['choix_donne'],
        bonneReponse = j['bonne_reponse'],
        estJuste = _int(j['est_juste']) == 1,
        page = j['num_page'] == null ? null : _int(j['num_page']);
  final int numero;
  final String enonce;
  final String? explication;
  final String? choixDonne;
  final String bonneReponse;
  final bool estJuste;
  final int? page;
}

class ResultatTentative {
  ResultatTentative.fromJson(Map<String, dynamic> j)
      : score = _double(j['score']) ?? 0,
        nbCartes = _int(j['nb_cartes_creees']),
        correction = (j['correction'] as List).map((c) => Correction.fromJson(c)).toList();
  final double score;
  final int nbCartes;
  final List<Correction> correction;
}

class Carte {
  Carte.fromJson(Map<String, dynamic> j)
      : id = _int(j['carte_id']),
        enonce = j['enonce'],
        explication = j['explication'],
        bonneReponse = j['bonne_reponse'] ?? '',
        matiere = j['matiere'] ?? '',
        couleur = j['couleur'] ?? '#4F46E5',
        document = j['document'] ?? '',
        page = j['num_page'] == null ? null : _int(j['num_page']),
        repetitions = _int(j['repetitions']),
        retard = _int(j['jours_de_retard']),
        intervalles = ((j['intervalles'] as Map?) ?? {}).map((k, v) => MapEntry(k as String, _int(v)));
  final int id;
  final String enonce;
  final String? explication;
  final String bonneReponse;
  final String matiere;
  final String couleur;
  final String document;
  final int? page;
  final int repetitions;
  final int retard;
  final Map<String, int> intervalles;
}

class Parametre {
  Parametre.fromJson(Map<String, dynamic> j)
      : cle = j['cle'],
        valeur = j['valeur'],
        description = j['description'] ?? '';
  final String cle;
  final String valeur;
  final String description;
}
