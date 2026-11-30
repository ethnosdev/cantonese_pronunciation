import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/audio_bundle_repository.dart';

typedef LaunchUrlFn = Future<bool> Function(Uri url);

/// About, CC BY 4.0 / CC0 licensing credits, and open-source licenses.
class AboutCreditsScreen extends StatelessWidget {
  AboutCreditsScreen({super.key, LaunchUrlFn? launchUrlFn})
    : _launchUrl =
          launchUrlFn ??
          ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

  final LaunchUrlFn _launchUrl;

  Future<void> _open(String url) async {
    await _launchUrl(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Audio Corpus & Attribution',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Audio recordings (5,358 unmodified Ogg Opus clips by native '
                'Hong Kong Cantonese speaker kt) and syllable index metadata '
                'are from 「粵音資料集叢」 (jyut.net), licensed under CC BY 4.0 '
                'and provided as-is without warranty.',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ActionChip(
                    label: const Text('jyut.net'),
                    onPressed: () => _open(AudioBundleRepository.jyutnetUrl),
                  ),
                  ActionChip(
                    label: const Text('CC BY 4.0'),
                    onPressed: () => _open(AudioBundleRepository.ccByUrl),
                  ),
                  ActionChip(
                    label: const Text('Audio Source Repo'),
                    onPressed: () => _open(AudioBundleRepository.audioRepoUrl),
                  ),
                ],
              ),
              const Divider(height: 28),
              Text(
                'Application License',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'First-party application source code is dedicated under CC0 1.0 '
                'Universal. Bundled audio assets and syllable metadata are '
                'licensed under CC BY 4.0. Third-party Flutter/Dart libraries '
                '(including flutter_soloud/SoLoud, Xiph libopus/libogg, and '
                'sqflite) carry their respective open-source licenses.',
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'Cantonese Pronunciation',
                ),
                child: const Text('View Open-Source Licenses'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
