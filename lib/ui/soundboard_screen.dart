import 'package:material_ui/material_ui.dart';

import '../audio/audio_playback_service.dart';
import '../core/jyutping_constants.dart';
import '../core/syllable_models.dart';
import '../data/audio_bundle_repository.dart';
import '../data/syllable_repository.dart';

/// Free-play reference browser grouped by final with 6-tone play rows
/// and a reorderable/dismissible syllable comparison bar.
class SoundboardScreen extends StatefulWidget {
  const SoundboardScreen({
    super.key,
    required this.syllableRepository,
    required this.bundleRepository,
    required this.audioService,
    this.initialTier = DatasetTier.allRecorded,
  });

  final SyllableRepository syllableRepository;
  final AudioBundleRepository bundleRepository;
  final AudioPlaybackService audioService;
  final DatasetTier initialTier;

  @override
  State<SoundboardScreen> createState() => _SoundboardScreenState();
}

class _SoundboardScreenState extends State<SoundboardScreen> {
  static const List<DatasetTier> _soundboardTiers = [
    DatasetTier.pri0,
    DatasetTier.allRecorded,
  ];

  static final Map<String, int> _finalOrderIndex = _buildFinalOrderIndex();

  static Map<String, int> _buildFinalOrderIndex() {
    final map = <String, int>{};
    var index = 0;
    for (final group in JyutpingConstants.finalGroups) {
      for (final f in group.finals) {
        map[f] = index++;
      }
    }
    return map;
  }

  late DatasetTier _tier = _soundboardTiers.contains(widget.initialTier)
      ? widget.initialTier
      : DatasetTier.allRecorded;
  List<SyllableEntry> _entries = const [];
  List<String> _finals = const [];
  String? _selectedFinal;
  bool _loading = true;

  final List<SyllableEntry> _comparisonChips = [];
  final Map<String, GlobalKey> _chipKeys = {};
  final ScrollController _comparisonScrollController = ScrollController();
  String? _activeComparisonSyllable;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comparisonScrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final pool = await widget.syllableRepository.loadPool(_tier);
    final finalsSet = <String>{};
    for (final e in pool) {
      finalsSet.add('${e.nucleus}${e.coda}');
    }
    final finals = finalsSet.toList()
      ..sort((a, b) {
        final ia = _finalOrderIndex[a];
        final ib = _finalOrderIndex[b];
        if (ia != null && ib != null) return ia.compareTo(ib);
        if (ia != null) return -1;
        if (ib != null) return 1;
        return a.compareTo(b);
      });
    if (!mounted) return;
    setState(() {
      _entries = pool;
      _finals = finals;
      if (_selectedFinal == null || !finalsSet.contains(_selectedFinal)) {
        _selectedFinal = finals.isNotEmpty ? finals.first : null;
      }
      _loading = false;
    });
  }

  Future<void> _play(SyllableEntry entry) async {
    try {
      final fullPath = await widget.bundleRepository.resolveAudioFilePath(
        entry.path,
      );
      await widget.audioService.playFile(fullPath);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not play ${entry.syllable}.')),
      );
    }
  }

  Future<void> _onTapGridEntry(SyllableEntry entry) async {
    final alreadyPresent = _comparisonChips.any(
      (e) => e.syllable == entry.syllable,
    );
    setState(() {
      if (!alreadyPresent) {
        _comparisonChips.add(entry);
      }
      _activeComparisonSyllable = entry.syllable;
    });
    _scrollToComparisonChip(entry.syllable);
    await _play(entry);
  }

  Future<void> _onTapComparisonChip(SyllableEntry entry) async {
    setState(() {
      _activeComparisonSyllable = entry.syllable;
    });
    await _play(entry);
  }

  void _scrollToComparisonChip(String syllable) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _chipKeys[syllable]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  void _onReorderChips(int oldIndex, int newIndex) {
    setState(() {
      final item = _comparisonChips.removeAt(oldIndex);
      _comparisonChips.insert(newIndex, item);
    });
  }

  void _dismissComparisonChip(String syllable) {
    setState(() {
      _comparisonChips.removeWhere((e) => e.syllable == syllable);
      _chipKeys.remove(syllable);
      if (_activeComparisonSyllable == syllable) {
        _activeComparisonSyllable = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final matching = _selectedFinal == null
        ? const <SyllableEntry>[]
        : _entries
              .where((e) => '${e.nucleus}${e.coda}' == _selectedFinal)
              .toList();

    final byInitial = <String, Map<int, SyllableEntry>>{};
    for (final e in matching) {
      byInitial.putIfAbsent(e.initial, () => {})[e.tone] = e;
    }
    final initials = byInitial.keys.toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Soundboard'),
        actions: [
          PopupMenuButton<DatasetTier>(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Word pool',
            initialValue: _tier,
            onSelected: (t) {
              if (t != _tier) {
                _tier = t;
                _load();
              }
            },
            itemBuilder: (_) => [
              for (final t in _soundboardTiers)
                CheckedPopupMenuItem<DatasetTier>(
                  value: t,
                  checked: _tier == t,
                  child: Text(t.label),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: _comparisonChips.isEmpty
                            ? const SizedBox.shrink()
                            : _ComparisonChipsBar(
                                chips: _comparisonChips,
                                activeSyllable: _activeComparisonSyllable,
                                scrollController: _comparisonScrollController,
                                chipKeys: _chipKeys,
                                onTapChip: _onTapComparisonChip,
                                onReorder: _onReorderChips,
                                onDismissChip: _dismissComparisonChip,
                              ),
                      ),
                      _FinalsSelectorBar(
                        finals: _finals,
                        selectedFinal: _selectedFinal,
                        onSelectFinal: (f) =>
                            setState(() => _selectedFinal = f),
                      ),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                          itemCount: initials.length,
                          itemBuilder: (context, index) {
                            final ini = initials[index];
                            final toneMap = byInitial[ini]!;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 36,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        ini.isEmpty ? '-' : ini,
                                        semanticsLabel: ini.isEmpty
                                            ? 'No initial'
                                            : null,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                  for (var t = 1; t <= 6; t++) ...[
                                    if (t > 1) const SizedBox(width: 4),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: toneMap[t] != null
                                            ? () => _onTapGridEntry(toneMap[t]!)
                                            : null,
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          minimumSize: const Size(0, 32),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(
                                          '$t',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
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

class _ComparisonChipsBar extends StatelessWidget {
  const _ComparisonChipsBar({
    required this.chips,
    required this.activeSyllable,
    required this.scrollController,
    required this.chipKeys,
    required this.onTapChip,
    required this.onReorder,
    required this.onDismissChip,
  });

  final List<SyllableEntry> chips;
  final String? activeSyllable;
  final ScrollController scrollController;
  final Map<String, GlobalKey> chipKeys;
  final void Function(SyllableEntry entry) onTapChip;
  final void Function(int oldIndex, int newIndex) onReorder;
  final void Function(String syllable) onDismissChip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        scrollController: scrollController,
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: chips.length,
        onReorderItem: onReorder,
        proxyDecorator: (child, index, animation) {
          return Transform.scale(
            scale: 1.05,
            child: Material(type: MaterialType.transparency, child: child),
          );
        },
        itemBuilder: (context, index) {
          final entry = chips[index];
          final chipKey = chipKeys.putIfAbsent(entry.syllable, GlobalKey.new);
          final isActive = entry.syllable == activeSyllable;

          return Dismissible(
            key: ValueKey('comparison-${entry.syllable}'),
            direction: DismissDirection.vertical,
            onDismissed: (_) => onDismissChip(entry.syllable),
            child: ReorderableDelayedDragStartListener(
              index: index,
              child: Padding(
                key: chipKey,
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(entry.syllable),
                  selected: isActive,
                  showCheckmark: false,
                  onSelected: (_) => onTapChip(entry),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FinalsSelectorBar extends StatelessWidget {
  const _FinalsSelectorBar({
    required this.finals,
    required this.selectedFinal,
    required this.onSelectFinal,
  });

  final List<String> finals;
  final String? selectedFinal;
  final void Function(String finalStr) onSelectFinal;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: finals.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final f = finals[index];
          return ChoiceChip(
            label: Text(f),
            selected: f == selectedFinal,
            showCheckmark: false,
            onSelected: (_) => onSelectFinal(f),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          );
        },
      ),
    );
  }
}
