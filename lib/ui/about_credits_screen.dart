import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/audio_bundle_repository.dart';
import 'widgets/app_logo.dart';

typedef LaunchUrlFn = Future<bool> Function(Uri url);
typedef PackageInfoLoader = Future<PackageInfo> Function();

/// About screen displaying app info, acknowledgements, source link, and contact.
class AboutCreditsScreen extends StatefulWidget {
  AboutCreditsScreen({
    super.key,
    LaunchUrlFn? launchUrlFn,
    PackageInfoLoader? packageInfoLoader,
  }) : _launchUrl =
           launchUrlFn ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)),
       _loadPackageInfo = packageInfoLoader ?? PackageInfo.fromPlatform;

  static const String appRepoUrl =
      'https://github.com/ethnosdev/cantonese_pronunciation';
  static const String contactEmail = 'contact@ethnos.dev';

  final LaunchUrlFn _launchUrl;
  final PackageInfoLoader _loadPackageInfo;

  @override
  State<AboutCreditsScreen> createState() => _AboutCreditsScreenState();
}

class _AboutCreditsScreenState extends State<AboutCreditsScreen> {
  late final TapGestureRecognizer _ccByRecognizer;
  late final TapGestureRecognizer _cc0Recognizer;
  late final TapGestureRecognizer _jyutnetRecognizer;
  late final TapGestureRecognizer _audioRepoRecognizer;
  late final TapGestureRecognizer _appRepoRecognizer;

  String? _version;
  Timer? _copiedTimer;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _ccByRecognizer = TapGestureRecognizer()
      ..onTap = () => _open(AudioBundleRepository.ccByUrl);
    _cc0Recognizer = TapGestureRecognizer()
      ..onTap = () => _open(AudioBundleRepository.cc0Url);
    _jyutnetRecognizer = TapGestureRecognizer()
      ..onTap = () => _open(AudioBundleRepository.jyutnetUrl);
    _audioRepoRecognizer = TapGestureRecognizer()
      ..onTap = () => _open(AudioBundleRepository.audioRepoUrl);
    _appRepoRecognizer = TapGestureRecognizer()
      ..onTap = () => _open(AboutCreditsScreen.appRepoUrl);
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    try {
      final info = await widget._loadPackageInfo();
      if (!mounted) return;
      setState(() => _version = info.version);
    } catch (_) {
      // Ignore if platform package info is unavailable (e.g. unit tests).
    }
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _ccByRecognizer.dispose();
    _cc0Recognizer.dispose();
    _jyutnetRecognizer.dispose();
    _audioRepoRecognizer.dispose();
    _appRepoRecognizer.dispose();
    super.dispose();
  }

  Future<void> _open(String url) async {
    await widget._launchUrl(Uri.parse(url));
  }

  Future<void> _copyEmail() async {
    await Clipboard.setData(
      const ClipboardData(text: AboutCreditsScreen.contactEmail),
    );
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bodyStyle = theme.textTheme.bodyMedium;
    final headingStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final linkStyle = bodyStyle?.copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: [
                const Center(child: AppLogo(size: 80)),
                const SizedBox(height: 10),
                Text(
                  _version != null ? 'Version $_version' : '',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),
                Text('Acknowledgements', style: headingStyle),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: bodyStyle,
                    children: [
                      const TextSpan(
                        text:
                            'Thank you to native Hong Kong Cantonese speaker '
                            'KT Shek for making the audio recordings and '
                            'syllable metadata used in this app freely '
                            'available under the permissive ',
                      ),
                      TextSpan(
                        text: 'CC BY 4.0 license',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _ccByRecognizer,
                      ),
                      const TextSpan(text: '. They are available at '),
                      TextSpan(
                        text: 'jyut.net',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _jyutnetRecognizer,
                      ),
                      const TextSpan(text: ' and on '),
                      TextSpan(
                        text: 'GitHub',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _audioRepoRecognizer,
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Text('App source code', style: headingStyle),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: bodyStyle,
                    children: [
                      const TextSpan(
                        text:
                            'The source code for this app is dedicated to the ',
                      ),
                      TextSpan(
                        text: 'public domain (CC0 1.0)',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _cc0Recognizer,
                      ),
                      const TextSpan(text: ' and is available on '),
                      TextSpan(
                        text: 'GitHub',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _appRepoRecognizer,
                      ),
                      const TextSpan(
                        text:
                            '. If you have any questions or comments about '
                            'this app, you can reach the developer by email.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                Center(
                  child: OutlinedButton.icon(
                    onPressed: _copyEmail,
                    icon: Icon(_copied ? Icons.check : Icons.copy, size: 18),
                    label: Text(
                      _copied ? 'Copied' : AboutCreditsScreen.contactEmail,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
