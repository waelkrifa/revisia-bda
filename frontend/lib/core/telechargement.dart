import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Déclenche le téléchargement d'un fichier dans le navigateur : les octets
/// sont placés dans un Blob, puis un lien <a download> temporaire est cliqué.
/// Le PDF est récupéré par Dio (avec le jeton JWT dans l'en-tête), ce qui
/// marche aussi bien en local qu'avec le lien de partage (same-origin), sans
/// jamais mettre le jeton dans une URL.
void telechargerFichier(List<int> octets, String nom, {String type = 'application/pdf'}) {
  final blob = web.Blob([Uint8List.fromList(octets).toJS].toJS, web.BlobPropertyBag(type: type));
  final url = web.URL.createObjectURL(blob);
  final lien = web.HTMLAnchorElement()
    ..href = url
    ..download = nom
    ..style.display = 'none';
  web.document.body?.append(lien);
  lien.click();
  lien.remove();
  // le navigateur a lu le Blob au clic : l'URL peut être libérée ensuite
  Future<void>.delayed(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
}
