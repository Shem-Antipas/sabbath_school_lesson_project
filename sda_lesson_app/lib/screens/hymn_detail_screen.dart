import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Required for Clipboard
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_share_info.dart';
import '../services/app_resume_state_service.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import '../providers/hymnal_provider.dart';
import '../theme/app_colors.dart';

class HymnDetailScreen extends ConsumerStatefulWidget {
  final Hymn initialHymn;
  final List<Hymn> allHymns;

  const HymnDetailScreen({
    super.key,
    required this.initialHymn,
    required this.allHymns,
  });

  @override
  ConsumerState<HymnDetailScreen> createState() => _HymnDetailScreenState();
}

class _HymnDetailScreenState extends ConsumerState<HymnDetailScreen> {
  late PageController _pageController;
  late int _currentIndex;
  late List<Hymn> _hymns;
  final int _resumeSession = AppResumeStateService.claimResumeSession();

  @override
  void initState() {
    super.initState();
    _hymns = List<Hymn>.from(widget.allHymns);
    _currentIndex = _hymns.indexWhere((h) => h.id == widget.initialHymn.id);
    if (_currentIndex == -1) _currentIndex = 0;
    _pageController = PageController(initialPage: _currentIndex);
    _saveHymnResumeResource();
  }

  @override
  void dispose() {
    _pageController.dispose();
    String? currentHymnId;
    if (_hymns.isNotEmpty &&
        _currentIndex >= 0 &&
        _currentIndex < _hymns.length) {
      currentHymnId = _hymns[_currentIndex].id.toString();
    }
    unawaited(
      AppResumeStateService.clearResourceIfMatches(
        type: 'hymn',
        idKey: 'hymnId',
        idValue: currentHymnId,
        session: _resumeSession,
      ).catchError((_) {}),
    );
    super.dispose();
  }

  // --- 🔍 FIXED: SEARCH & KEYPAD LOGIC ---

  void _showHymnSearchDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      // 1. Rename this context to 'dialogContext' to avoid confusion
      builder: (dialogContext) {
        String inputNumber = "";

        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final appColors = Theme.of(context).extension<AppColors>();
            final bgColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
            final textColor = isDark ? Colors.white : Colors.black;

            void handlePress(String value) {
              if (value == 'GO') {
                // 2. Pass 'dialogContext' explicitly to the jump function
                _jumpToHymn(inputNumber, dialogContext);
              } else {
                setDialogState(() {
                  if (value == 'DEL') {
                    if (inputNumber.isNotEmpty) {
                      inputNumber = inputNumber.substring(
                        0,
                        inputNumber.length - 1,
                      );
                    }
                  } else {
                    if (inputNumber.length < 4) {
                      inputNumber += value;
                    }
                  }
                });
              }
            }

            return Dialog(
              backgroundColor: bgColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "Go to Hymn Number",
                      style: TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                    const SizedBox(height: 15),

                    // Display Box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.black38 : Colors.grey[200],
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: inputNumber.isNotEmpty
                              ? appColors!.accent
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          inputNumber.isEmpty ? "- - -" : inputNumber,
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : appColors!.accent,
                            letterSpacing: 4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Keypad Grid
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 12,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 1.4,
                          ),
                      itemBuilder: (context, index) {
                        String label;
                        if (index < 9) {
                          label = '${index + 1}';
                        } else if (index == 9) {
                          label = 'DEL';
                        } else if (index == 10) {
                          label = '0';
                        } else {
                          label = 'GO';
                        }

                        bool isGo = label == 'GO';
                        bool isDel = label == 'DEL';

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => handlePress(label),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isGo
                                    ? appColors!.accent
                                    : (isDark
                                          ? Colors.grey[800]!
                                          : Colors.white),
                                borderRadius: BorderRadius.circular(10),
                                border: isGo
                                    ? null
                                    : Border.all(
                                        color: Colors.grey.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                boxShadow: isGo
                                    ? [
                                        BoxShadow(
                                          color: appColors!.accent.withValues(
                                            alpha: 0.4,
                                          ),
                                          blurRadius: 8,
                                          offset: const Offset(0, 4),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: isDel
                                  ? Icon(
                                      Icons.backspace_rounded,
                                      color: textColor,
                                      size: 22,
                                    )
                                  : Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: isGo ? Colors.white : textColor,
                                      ),
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ✅ FIXED: Takes 'dialogContext' to pop the correct window
  void _jumpToHymn(String numberStr, BuildContext dialogContext) {
    if (numberStr.isEmpty) return;

    int? searchId = int.tryParse(numberStr);

    final index = _hymns.indexWhere((h) {
      return h.id.toString() == numberStr ||
          (searchId != null && h.id == searchId);
    });

    if (index != -1) {
      // 1. Close the Dialog (using the dialog's context)
      Navigator.pop(dialogContext);

      // 2. Jump to the page (using the screen's controller)
      // Small delay prevents animation stutter
      Future.delayed(const Duration(milliseconds: 50), () {
        if (mounted) {
          _pageController.jumpToPage(index);
        }
      });
    } else {
      // Error: Keep dialog open and show snackbar
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Hymn #$numberStr not found."),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1500),
        ),
      );
    }
  }

  // --- COPY LOGIC ---
  void _copyToClipboard(Hymn hymn) {
    String formattedLyrics = _formatForClipboard(hymn.htmlContent);
    String copyText =
        """
${Hymn.cleanTitle(hymn.title)}
${hymn.topic}

$formattedLyrics

Shared from Advent Study Hub
${AppShareInfo.playStoreUrl}
""";
    Clipboard.setData(ClipboardData(text: copyText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Hymn copied with formatting!")),
    );
  }

  String _formatForClipboard(String content) {
    if (!content.contains("<")) return content;
    String processed = content;
    processed = processed.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    processed = processed.replaceAll(
      RegExp(r'</(p|div)>', caseSensitive: false),
      '\n\n',
    );
    processed = processed.replaceAll(
      RegExp(r'<[^>]*>', multiLine: true, caseSensitive: true),
      '',
    );
    processed = processed.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return processed.trim();
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = ref.watch(hymnFontSizeProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final bgColor = isDark ? const Color(0xFF121212) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final iconColor = isDark ? Colors.white : appColors!.accent;

    final currentHymn = _hymns[_currentIndex];
    final audioState = ref.watch(audioProvider);
    final currentLanguage = ref.watch(hymnLanguageProvider);
    final collections = ref.watch(hymnCollectionsProvider).valueOrNull;
    final isFavourite =
        collections?.values.any((ids) => ids.contains(currentHymn.id)) ?? false;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: iconColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          "Hymn ${currentHymn.id}",
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: Icon(
              isFavourite
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              color: iconColor,
            ),
            tooltip: isFavourite
                ? "Remove from favourites"
                : "Add to favourites",
            onPressed: () async {
              await toggleHymnInCollection(
                language: currentLanguage,
                hymnId: currentHymn.id,
              );
              ref.read(hymnCollectionsRefreshProvider.notifier).state++;
            },
          ),
          IconButton(
            icon: Icon(Icons.playlist_add_rounded, color: iconColor),
            tooltip: "Collections",
            onPressed: () => _showCollectionsSheet(currentHymn),
          ),
          IconButton(
            icon: Icon(Icons.copy, color: iconColor),
            tooltip: "Copy to Clipboard",
            onPressed: () => _copyToClipboard(currentHymn),
          ),
          IconButton(
            icon: Icon(Icons.edit_note_rounded, color: iconColor),
            tooltip: "Edit Hymn",
            onPressed: () => _showEditHymnSheet(currentHymn),
          ),
          IconButton(
            icon: Icon(Icons.slideshow_rounded, color: iconColor),
            tooltip: "Presentation Mode",
            onPressed: () => _openPresentation(currentHymn),
          ),
          IconButton(
            icon: Icon(Icons.text_fields, color: iconColor),
            onPressed: () => _showFontControl(context, ref, isDark),
          ),
        ],
      ),

      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 90.0),
        child: FloatingActionButton(
          onPressed: _showHymnSearchDialog,
          backgroundColor: appColors!.accent,
          elevation: 4,
          child: const Icon(Icons.search, color: Colors.white, size: 28),
        ),
      ),
      body: SelectionArea(
        child: PageView.builder(
          controller: _pageController,
          itemCount: _hymns.length,
          onPageChanged: (index) {
            setState(() {
              _currentIndex = index;
            });
            _saveHymnResumeResource();
          },
          itemBuilder: (context, index) {
            final hymn = _hymns[index];
            return _buildHymnContent(hymn, fontSize, isDark);
          },
        ),
      ),
      bottomNavigationBar: audioState.currentHymn != null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                color: isDark ? const Color(0xFF1A1A1A) : Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        "MIDI Playback",
                        style: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black87,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: appColors!.accent,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 28),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final ok = await ref
                            .read(audioProvider.notifier)
                            .playHymn(currentHymn);
                        if (!ok && mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                "No MIDI file found for Hymn ${currentHymn.id} in this language.",
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildHymnContent(Hymn hymn, double fontSize, bool isDark) {
    final appColors = Theme.of(context).extension<AppColors>();
    bool isHtml = hymn.htmlContent.contains("<");
    final sections = hymn.sections;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'HYMN ${hymn.id} • ${Hymn.cleanTitle(hymn.title).toUpperCase()}',
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : appColors!.accent,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hymn.topic,
            style: TextStyle(
              fontSize: 14,
              fontStyle: FontStyle.italic,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          const Divider(height: 40, thickness: 1, indent: 50, endIndent: 50),

          sections.length > 1 || sections.any((section) => section.isChorus)
              ? _buildStructuredContent(sections, fontSize, isDark)
              : isHtml
              ? _buildHtmlContent(hymn.htmlContent, fontSize, isDark)
              : _buildPlainContent(hymn.htmlContent, fontSize, isDark),

          const SizedBox(height: 120),
        ],
      ),
    );
  }

  Future<void> _showCollectionsSheet(Hymn hymn) async {
    final language = ref.read(hymnLanguageProvider);
    final collections = Map<String, List<int>>.from(
      await loadHymnCollections(language),
    ).map((key, value) => MapEntry(key, List<int>.from(value)));
    collections.putIfAbsent(defaultHymnCollectionName, () => <int>[]);

    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HymnCollectionsSheet(
        hymn: hymn,
        language: language,
        initialCollections: collections,
        onChanged: () {
          if (!mounted) return;
          ref.read(hymnCollectionsRefreshProvider.notifier).state++;
        },
      ),
    );
  }

  void _openPresentation(Hymn hymn) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => HymnPresentationScreen(
          hymn: hymn,
          plainLyrics: _formatForClipboard(hymn.htmlContent),
          allHymns: _hymns,
        ),
      ),
    );
  }

  Future<void> _showEditHymnSheet(Hymn hymn) async {
    final language = ref.read(hymnLanguageProvider);
    final result = await Navigator.of(context, rootNavigator: true).push<Hymn?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => HymnEditScreen(
          hymn: hymn,
          language: language,
          initialLyrics: _formatForClipboard(hymn.htmlContent),
        ),
      ),
    );
    if (!mounted || result == null) return;

    setState(() {
      final index = _hymns.indexWhere((h) => h.id == result.id);
      if (index != -1) {
        _hymns[index] = result;
        _currentIndex = index;
      }
    });
    _saveHymnResumeResource();
    ref.invalidate(allHymnsProvider);
  }

  void _saveHymnResumeResource() {
    if (_hymns.isEmpty ||
        _currentIndex < 0 ||
        _currentIndex >= _hymns.length) {
      return;
    }
    final hymn = _hymns[_currentIndex];
    final language = ref.read(hymnLanguageProvider);
    unawaited(
      AppResumeStateService.saveResource(
        AppResumeResource(
          type: 'hymn',
          tabIndex: 2,
          payload: {
            'hymnId': hymn.id,
            'hymnTitle': Hymn.cleanTitle(hymn.title),
            'language': language.name,
          },
          savedAt: DateTime.now(),
        ),
        session: _resumeSession,
      ).catchError((_) {}),
    );
  }

  Widget _buildHtmlContent(String htmlString, double fontSize, bool isDark) {
    return HtmlWidget(
      '<div style="text-align: center;">$htmlString</div>',
      textStyle: TextStyle(
        fontSize: fontSize,
        height: 1.6,
        color: isDark ? Colors.white : Colors.black87,
        fontFamily: 'Serif',
      ),
      customStylesBuilder: (element) {
        if (element.localName == 'h1') return {'display': 'none'};
        return null;
      },
    );
  }

  Widget _buildStructuredContent(
    List<HymnSection> sections,
    double fontSize,
    bool isDark,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    final labelColor = isDark ? Colors.white70 : appColors!.accent;
    final chorusLabelColor = isDark ? Colors.white : appColors!.accent;
    final chorusBackgroundColor = isDark
        ? appColors!.surface.withValues(alpha: 0.72)
        : appColors!.accent.withValues(alpha: 0.12);
    return Column(
      children: sections.map((section) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: section.isChorus
                      ? chorusBackgroundColor
                      : labelColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  section.label.toUpperCase(),
                  style: TextStyle(
                    color: section.isChorus ? chorusLabelColor : labelColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                section.lines.join('\n'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.6,
                  fontFamily: 'Serif',
                  fontStyle: section.isChorus
                      ? FontStyle.italic
                      : FontStyle.normal,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPlainContent(String text, double fontSize, bool isDark) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: fontSize,
        height: 1.6,
        fontFamily: 'Serif',
        color: isDark ? Colors.white : Colors.black87,
      ),
    );
  }

  void _showFontControl(BuildContext context, WidgetRef ref, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final appColors = Theme.of(context).extension<AppColors>();
          final currentSize = ref.watch(hymnFontSizeProvider);
          final textColor = isDark ? Colors.white : Colors.black;

          return Container(
            padding: const EdgeInsets.all(25),
            height: 160,
            child: Column(
              children: [
                Text(
                  "ADJUST TEXT SIZE",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Icon(Icons.format_size, size: 16, color: Colors.grey[400]),
                    Expanded(
                      child: Slider(
                        activeColor: appColors!.accent,
                        inactiveColor: isDark
                            ? Colors.grey[700]
                            : Colors.grey[300],
                        value: currentSize,
                        min: 16,
                        max: 40,
                        onChanged: (val) =>
                            ref.read(hymnFontSizeProvider.notifier).state = val,
                      ),
                    ),
                    Icon(Icons.format_size, size: 32, color: appColors!.accent),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HymnCollectionsSheet extends StatefulWidget {
  final Hymn hymn;
  final HymnLanguage language;
  final Map<String, List<int>> initialCollections;
  final VoidCallback onChanged;

  const _HymnCollectionsSheet({
    required this.hymn,
    required this.language,
    required this.initialCollections,
    required this.onChanged,
  });

  @override
  State<_HymnCollectionsSheet> createState() => _HymnCollectionsSheetState();
}

class _HymnCollectionsSheetState extends State<_HymnCollectionsSheet> {
  late final TextEditingController _controller;
  late Map<String, List<int>> _collections;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _collections = widget.initialCollections.map(
      (key, value) => MapEntry(key, List<int>.from(value)..sort()),
    );
    _collections.putIfAbsent(defaultHymnCollectionName, () => <int>[]);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    if (_saving) return;
    setState(() => _saving = true);
    await saveHymnCollections(widget.language, _collections);
    widget.onChanged();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _toggleCollection(String name, bool selected) async {
    final ids = _collections[name] ?? <int>[];
    final next = ids.toSet();
    if (selected) {
      next.add(widget.hymn.id);
    } else {
      next.remove(widget.hymn.id);
    }

    setState(() => _collections[name] = next.toList()..sort());
    await _persist();
  }

  Future<void> _addCollection() async {
    final name = _controller.text.trim();
    if (name.isEmpty) return;

    setState(() {
      _collections.putIfAbsent(name, () => <int>[]);
      _collections[name] = {..._collections[name]!, widget.hymn.id}.toList()
        ..sort();
      _controller.clear();
    });
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final names = _collections.keys.toList()..sort();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Hymn ${widget.hymn.id} to collections',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: names.length,
                  itemBuilder: (context, index) {
                    final name = names[index];
                    final ids = _collections[name] ?? <int>[];
                    final selected = ids.contains(widget.hymn.id);
                    return CheckboxListTile(
                      value: selected,
                      activeColor: appColors!.accent,
                      title: Text(name),
                      subtitle: Text('${ids.length} hymns'),
                      onChanged: _saving
                          ? null
                          : (checked) =>
                                _toggleCollection(name, checked == true),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saving ? null : _addCollection(),
                      decoration: InputDecoration(
                        hintText: 'New collection name',
                        filled: true,
                        fillColor: isDark
                            ? Colors.white10
                            : const Color(0xFFF2F2F2),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _saving ? null : _addCollection,
                    child: _saving
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Add'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HymnEditScreen extends StatefulWidget {
  final Hymn hymn;
  final HymnLanguage language;
  final String initialLyrics;

  const HymnEditScreen({
    super.key,
    required this.hymn,
    required this.language,
    required this.initialLyrics,
  });

  @override
  State<HymnEditScreen> createState() => _HymnEditScreenState();
}

class _HymnEditScreenState extends State<HymnEditScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _lyricsController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: Hymn.cleanTitle(widget.hymn.title),
    );
    _lyricsController = TextEditingController(text: widget.initialLyrics);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _lyricsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = Hymn.cleanTitle(_titleController.text);
    final lyrics = _lyricsController.text.trim();
    if (title.isEmpty || lyrics.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Title and lyrics cannot be empty.')),
      );
      return;
    }

    setState(() => _saving = true);
    final updated = widget.hymn.copyWith(
      title: title,
      lyrics: lyrics,
      htmlContent: lyrics,
    );
    try {
      await saveHymnUserEdit(
        language: widget.language,
        hymn: widget.hymn,
        title: title,
        lyrics: lyrics,
      );
      if (!mounted) return;
      Navigator.pop(context, updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save hymn edit: $e')));
    }
  }

  TextRange _safeSelectionRange({bool currentLineWhenCollapsed = false}) {
    final selection = _lyricsController.selection;
    final text = _lyricsController.text;
    var start = selection.start;
    var end = selection.end;
    if (!selection.isValid) {
      start = text.length;
      end = text.length;
    }
    if (start > end) {
      final tmp = start;
      start = end;
      end = tmp;
    }
    start = start.clamp(0, text.length).toInt();
    end = end.clamp(0, text.length).toInt();

    if (start == end && currentLineWhenCollapsed && text.isNotEmpty) {
      final cursor = start;
      final lineStart = text.lastIndexOf('\n', cursor > 0 ? cursor - 1 : 0) + 1;
      final nextLine = text.indexOf('\n', cursor);
      final lineEnd = nextLine == -1 ? text.length : nextLine;
      return TextRange(start: lineStart, end: lineEnd);
    }

    return TextRange(start: start, end: end);
  }

  void _replaceRange(TextRange range, String replacement) {
    final text = _lyricsController.text;
    final nextText = text.replaceRange(range.start, range.end, replacement);
    _lyricsController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(
        offset: range.start + replacement.length,
      ),
    );
  }

  void _showEditorHint(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      );
  }

  void _insertAtSelection(String value) {
    final range = _safeSelectionRange();
    final text = _lyricsController.text;
    final selected = text.substring(range.start, range.end);
    _replaceRange(range, '$value$selected');
  }

  void _transformSelection(
    String label,
    String Function(String value) transform, {
    bool currentLineWhenCollapsed = false,
  }) {
    final range = _safeSelectionRange(
      currentLineWhenCollapsed: currentLineWhenCollapsed,
    );
    if (range.start == range.end) {
      _showEditorHint('Select text first to apply $label.');
      return;
    }
    final text = _lyricsController.text;
    final selected = text.substring(range.start, range.end);
    _replaceRange(range, transform(selected));
  }

  void _prefixSelectedLines(String prefix) {
    _transformSelection(
      'list formatting',
      (value) => value
          .split('\n')
          .map((line) {
            if (line.trim().isEmpty || line.trimLeft().startsWith(prefix)) {
              return line;
            }
            final leading = RegExp(r'^\s*').firstMatch(line)?.group(0) ?? '';
            return '$leading$prefix${line.substring(leading.length)}';
          })
          .join('\n'),
      currentLineWhenCollapsed: true,
    );
  }

  void _wrapSelectedText(String label, String before, String after) {
    _transformSelection(label, (value) => '$before$value$after');
  }

  String _mapAsciiRunes(
    String value,
    int upperStart,
    int lowerStart,
    int? digitStart,
  ) {
    return String.fromCharCodes(
      value.runes.map((rune) {
        if (rune >= 65 && rune <= 90) return upperStart + (rune - 65);
        if (rune >= 97 && rune <= 122) return lowerStart + (rune - 97);
        if (digitStart != null && rune >= 48 && rune <= 57) {
          return digitStart + (rune - 48);
        }
        return rune;
      }),
    );
  }

  String _boldText(String value) =>
      _mapAsciiRunes(value, 0x1D400, 0x1D41A, 0x1D7CE);

  String _italicText(String value) =>
      _mapAsciiRunes(value, 0x1D434, 0x1D44E, null);

  String _combineEachVisibleChar(String value, String mark) {
    final buffer = StringBuffer();
    for (final rune in value.runes) {
      buffer.writeCharCode(rune);
      if (String.fromCharCode(rune).trim().isNotEmpty &&
          rune != 10 &&
          rune != 13) {
        buffer.write(mark);
      }
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0E0F12) : colorScheme.surface;
    final textColor = colorScheme.onSurface;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        foregroundColor: textColor,
        elevation: 0,
        iconTheme: IconThemeData(color: textColor),
        titleTextStyle: TextStyle(
          color: textColor,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        leading: BackButton(color: textColor),
        title: const Text('Edit Hymn'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_rounded, size: 18),
              label: const Text('Save'),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 120),
                children: [
                  TextField(
                    controller: _titleController,
                    maxLines: null,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 34,
                      height: 1.08,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Hymn title',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Hymn ${widget.hymn.id} • ${widget.hymn.topic}',
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 22),
                  TextField(
                    controller: _lyricsController,
                    minLines: 12,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 22,
                      height: 1.32,
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Edit hymn lyrics',
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withValues(alpha: 0.03)
                          : colorScheme.surfaceContainerHighest.withValues(
                              alpha: 0.35,
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.all(18),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF14171C)
                    : colorScheme.surfaceContainerHighest,
                border: Border(
                  top: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _EditToolButton(
                        label: 'H1',
                        onTap: () => _transformSelection(
                          'heading',
                          (value) => value.toUpperCase(),
                          currentLineWhenCollapsed: true,
                        ),
                      ),
                      _EditToolButton(
                        icon: Icons.format_list_bulleted_rounded,
                        onTap: () => _prefixSelectedLines('• '),
                      ),
                      _EditToolButton(
                        icon: Icons.format_quote_rounded,
                        onTap: () => _wrapSelectedText('quote', '"', '"'),
                      ),
                      _EditToolButton(
                        icon: Icons.format_bold_rounded,
                        onTap: () => _transformSelection('bold', _boldText),
                      ),
                      _EditToolButton(
                        icon: Icons.format_italic_rounded,
                        onTap: () => _transformSelection('italic', _italicText),
                      ),
                      _EditToolButton(
                        icon: Icons.link_rounded,
                        onTap: () => _insertAtSelection('https://'),
                      ),
                      _EditToolButton(
                        icon: Icons.format_underlined_rounded,
                        onTap: () => _transformSelection(
                          'underline',
                          (value) => _combineEachVisibleChar(value, '\u0332'),
                        ),
                      ),
                      _EditToolButton(
                        icon: Icons.strikethrough_s_rounded,
                        onTap: () => _transformSelection(
                          'strikethrough',
                          (value) => _combineEachVisibleChar(value, '\u0336'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditToolButton extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final VoidCallback onTap;

  const _EditToolButton({this.label, this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: IconButton.filledTonal(
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: colorScheme.primary.withValues(alpha: 0.10),
          foregroundColor: colorScheme.primary,
          minimumSize: const Size(44, 44),
        ),
        icon: label != null
            ? Text(label!, style: const TextStyle(fontWeight: FontWeight.w700))
            : Icon(icon),
      ),
    );
  }
}

class HymnPresentationScreen extends StatefulWidget {
  final Hymn hymn;
  final String plainLyrics;
  final List<Hymn> allHymns;

  const HymnPresentationScreen({
    super.key,
    required this.hymn,
    required this.plainLyrics,
    required this.allHymns,
  });

  @override
  State<HymnPresentationScreen> createState() => _HymnPresentationScreenState();
}

class _HymnPresentationScreenState extends State<HymnPresentationScreen> {
  late final PageController _pageController;
  late final FocusNode _focusNode;
  late Hymn _currentHymn;
  late List<String> _slides;
  Timer? _timer;
  int _index = 0;
  bool _autoAdvance = false;

  int get _pageCount => _slides.length + 1;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _focusNode = FocusNode(debugLabel: 'Hymn presentation shortcuts');
    _currentHymn = widget.hymn;
    _slides = _buildSlides(widget.plainLyrics);
    _enterPresentationMode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    _focusNode.dispose();
    _exitPresentationMode();
    super.dispose();
  }

  Future<void> _enterPresentationMode() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _exitPresentationMode() async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  List<String> _buildSlides(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    final chunks = normalized
        .split(RegExp(r'\n\s*\n+'))
        .map((chunk) => chunk.trim())
        .where((chunk) => chunk.isNotEmpty)
        .toList();
    return chunks.isEmpty ? <String>[normalized] : chunks;
  }

  void _toggleAutoAdvance() {
    setState(() => _autoAdvance = !_autoAdvance);
    _timer?.cancel();
    if (!_autoAdvance) return;

    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!_pageController.hasClients || _pageCount == 0) return;
      final next = (_index + 1) % _pageCount;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _goTo(int delta) {
    if (_pageCount == 0) return;
    final next = (_index + delta).clamp(0, _pageCount - 1);
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter) {
      _goTo(1);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp) {
      _goTo(-1);
    } else if (key == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
    }
  }

  String _plainLyricsFor(Hymn hymn) {
    return hymn.htmlContent
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .trim();
  }

  Future<void> _showHymnNumberPicker() async {
    String digits = '';
    final result = await showDialog<int>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (context) {
        final screen = MediaQuery.sizeOf(context);
        final isLandscape =
            MediaQuery.orientationOf(context) == Orientation.landscape;
        final maxWidth = isLandscape
            ? (screen.width * 0.34).clamp(280.0, 360.0)
            : (screen.width * 0.84).clamp(300.0, 420.0);
        final maxHeight = isLandscape
            ? (screen.height * 0.88).clamp(250.0, 330.0)
            : screen.height * 0.82;

        final appColors = Theme.of(context).extension<AppColors>();
        final dialogBg = appColors?.surface ?? const Color(0xFF05070B);
        final dialogText = appColors?.textPrimary ?? const Color(0xFFF6F8FF);
        final dialogMuted = appColors?.textSecondary ?? const Color(0xFFB8C0D4);

        Widget key(String label, {VoidCallback? onTap, IconData? icon}) {
          return FilledButton(
            style: FilledButton.styleFrom(
              padding: EdgeInsets.zero,
              backgroundColor:
                  appColors?.surfaceTint ??
                  Colors.white.withValues(alpha: 0.08),
              foregroundColor: dialogText,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(isLandscape ? 13 : 16),
              ),
            ),
            onPressed: onTap,
            child: icon == null
                ? Text(
                    label,
                    style: TextStyle(
                      fontSize: isLandscape ? 18 : 22,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : Icon(icon, size: isLandscape ? 20 : 24),
          );
        }

        return StatefulBuilder(
          builder: (context, setSheetState) {
            void addDigit(String digit) {
              if (digits.length >= 3) return;
              setSheetState(() => digits += digit);
            }

            void backspace() {
              if (digits.isEmpty) return;
              setSheetState(
                () => digits = digits.substring(0, digits.length - 1),
              );
            }

            void submit() {
              final number = int.tryParse(digits);
              if (number != null) Navigator.pop(context, number);
            }

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 14,
              ),
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: maxWidth,
                  maxHeight: maxHeight,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    isLandscape ? 12 : 18,
                    isLandscape ? 10 : 18,
                    isLandscape ? 12 : 18,
                    isLandscape ? 10 : 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Open hymn number',
                              style: TextStyle(
                                color: dialogText,
                                fontSize: isLandscape ? 16 : 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.pop(context),
                            icon: Icon(Icons.close_rounded, color: dialogMuted),
                          ),
                        ],
                      ),
                      SizedBox(height: isLandscape ? 6 : 14),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: isLandscape ? 6 : 16,
                        ),
                        decoration: BoxDecoration(
                          color:
                              appColors?.surfaceTint ??
                              Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          digits.isEmpty ? 'Enter hymn number' : digits,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: digits.isEmpty ? dialogMuted : dialogText,
                            fontSize: isLandscape ? 16 : 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      SizedBox(height: isLandscape ? 8 : 16),
                      GridView.count(
                        crossAxisCount: 3,
                        mainAxisSpacing: isLandscape ? 6 : 8,
                        crossAxisSpacing: isLandscape ? 6 : 8,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        childAspectRatio: isLandscape ? 3.15 : 1.65,
                        children: [
                          for (final digit in [
                            '1',
                            '2',
                            '3',
                            '4',
                            '5',
                            '6',
                            '7',
                            '8',
                            '9',
                          ])
                            key(digit, onTap: () => addDigit(digit)),
                          key(
                            'Clear',
                            onTap: () => setSheetState(() => digits = ''),
                          ),
                          key('0', onTap: () => addDigit('0')),
                          key(
                            '',
                            icon: Icons.backspace_rounded,
                            onTap: backspace,
                          ),
                        ],
                      ),
                      SizedBox(height: isLandscape ? 8 : 16),
                      SizedBox(
                        width: double.infinity,
                        height: isLandscape ? 36 : 48,
                        child: FilledButton.icon(
                          onPressed: digits.isEmpty ? null : submit,
                          icon: const Icon(Icons.search_rounded),
                          label: const Text('Open Hymn'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;
    if (result == null) {
      _focusNode.requestFocus();
      return;
    }

    final target = widget.allHymns
        .where((hymn) => hymn.id == result)
        .cast<Hymn?>()
        .firstWhere((hymn) => hymn != null, orElse: () => null);

    if (target == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Hymn $result was not found.')));
      _focusNode.requestFocus();
      return;
    }

    _timer?.cancel();
    setState(() {
      _currentHymn = target;
      _slides = _buildSlides(_plainLyricsFor(target));
      _index = 0;
      _autoAdvance = false;
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    await _enterPresentationMode();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final title = Hymn.cleanTitle(_currentHymn.title);
    final appColors = Theme.of(context).extension<AppColors>();
    final bgColor = appColors?.background ?? const Color(0xFF05070B);
    final textColor = appColors?.textPrimary ?? const Color(0xFFF6F8FF);
    final mutedTextColor = appColors?.textSecondary ?? const Color(0xFFB8C0D4);
    final accent = appColors?.accent ?? const Color(0xFF06275C);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: bgColor,
        body: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topRight,
                    radius: 1.1,
                    colors: [accent.withValues(alpha: 0.15), bgColor],
                  ),
                ),
              ),
            ),
            PageView.builder(
              controller: _pageController,
              itemCount: _pageCount,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) {
                final isTitleSlide = index == 0;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(56, 62, 56, 54),
                  child: Center(
                    child: SingleChildScrollView(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: isTitleSlide
                            ? Column(
                                key: const ValueKey('title-slide'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_currentHymn.id} - $title',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 42,
                                      height: 1.12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _currentHymn.topic,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: mutedTextColor,
                                      fontSize: 27,
                                      height: 1.2,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                key: ValueKey('slide-$index'),
                                _slides[index - 1],
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 34,
                                  height: 1.32,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'Serif',
                                ),
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Positioned(
              left: 12,
              top: 8,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close presentation',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: textColor),
                  ),
                  Text(
                    '${_currentHymn.id}',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 14,
              top: 8,
              child: Row(
                children: [
                  IconButton.filled(
                    tooltip: _autoAdvance
                        ? 'Stop auto slideshow'
                        : 'Start auto slideshow',
                    style: IconButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: appColors?.onAccent ?? Colors.white,
                    ),
                    onPressed: _toggleAutoAdvance,
                    icon: Icon(
                      _autoAdvance
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Open hymn number',
                    onPressed: _showHymnNumberPicker,
                    icon: Icon(Icons.dialpad_rounded, color: textColor),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 28,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < _pageCount; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: i == _index ? 12 : 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: i == _index
                            ? textColor
                            : textColor.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: IconButton(
                  onPressed: _index == 0 ? null : () => _goTo(-1),
                  icon: Icon(
                    Icons.chevron_left_rounded,
                    color: textColor.withValues(alpha: 0.7),
                    size: 40,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: IconButton(
                  onPressed: _index == _pageCount - 1 ? null : () => _goTo(1),
                  icon: Icon(
                    Icons.chevron_right_rounded,
                    color: textColor.withValues(alpha: 0.7),
                    size: 40,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
