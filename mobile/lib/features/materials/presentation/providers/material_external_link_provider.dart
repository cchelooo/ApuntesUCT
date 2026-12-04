import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Mecanismo inyectable para abrir enlaces externos validados en el navegador del dispositivo (#405).
typedef MaterialExternalLinkOpener = Future<bool> Function(Uri uri);

final materialExternalLinkOpenerProvider = Provider<MaterialExternalLinkOpener>(
  (_) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);
