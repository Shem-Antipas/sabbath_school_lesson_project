import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';

import '../services/app_share_info.dart';

import '../screens/bible_reader_screen.dart';
import '../screens/devotional_reader_screen.dart';
import '../screens/egw_book_detail_screen.dart';
import '../services/bible_api_service.dart';
import '../services/bible_notes_service.dart';
import '../services/resource_link_resolver.dart';
import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../utils/bible_reference_parser.dart';
import 'skeleton_loader.dart';

class BibleNotesSheet extends StatefulWidget {
  final String? chapterId;
  final String reference;
  final BibleVersion version;
  final String initialTitle;
  final String initialText;
  final bool showAllNotes;

  const BibleNotesSheet({
    super.key,
    this.chapterId,
    required this.reference,
    required this.version,
    this.initialTitle = '',
    this.initialText = '',
    this.showAllNotes = false,
  });

  @override
  State<BibleNotesSheet> createState() => _BibleNotesSheetState();
}

class _BibleNotesSheetState extends State<BibleNotesSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _textController;
  late final FocusNode _noteFocusNode;
  List<BibleNote> _notes = const <BibleNote>[];
  String? _editingId;
  bool _loading = true;
  bool _saving = false;

  String get _targetChapterId =>
      widget.chapterId ?? BibleNotesService.generalChapterId;

  String get _targetReference => widget.chapterId == null
      ? BibleNotesService.generalReference
      : widget.reference;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
    _textController = TextEditingController(text: widget.initialText);
    _noteFocusNode = FocusNode();
    _loadNotes();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _textController.dispose();
    _noteFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadNotes() async {
    try {
      final notes = widget.showAllNotes
          ? await BibleNotesService.loadAllNotes()
          : await BibleNotesService.loadNotesForChapter(
              chapterId: _targetChapterId,
              reference: _targetReference,
            );
      if (!mounted) return;
      setState(() {
        _notes = notes;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Could not load notes: $e")));
    }
  }

  Future<void> _saveCurrentNote() async {
    final text = _textController.text.trim();
    if (_saving) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Write a note before saving.")),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final title = _titleController.text.trim().isEmpty
          ? _targetReference
          : _titleController.text.trim();
      final editingId = _editingId;
      if (editingId == null) {
        await BibleNotesService.upsertNote(
          BibleNote.create(
            title: title,
            text: text,
            chapterId: _targetChapterId,
            reference: _targetReference,
          ),
        );
      } else {
        final existing = _notes.firstWhere(
          (note) => note.id == editingId,
          orElse: () => BibleNote.create(
            title: title,
            text: text,
            chapterId: _targetChapterId,
            reference: _targetReference,
          ),
        );
        await BibleNotesService.upsertNote(
          existing.copyWith(title: title, text: text),
        );
      }

      if (!mounted) return;
      _titleController.clear();
      _textController.clear();
      _editingId = null;
      await _loadNotes();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Note saved"),
          duration: Duration(milliseconds: 900),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Could not save note: $e")));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteNote(BibleNote note) async {
    if (_saving) return;
    setState(() => _saving = true);
    await BibleNotesService.deleteNote(note);
    if (!mounted) return;
    if (_editingId == note.id) {
      _editingId = null;
      _titleController.clear();
      _textController.clear();
    }
    await _loadNotes();
    if (mounted) setState(() => _saving = false);
  }

  void _editNote(BibleNote note) {
    setState(() {
      _editingId = note.id;
      _titleController.text = note.title;
      _textController.text = note.text;
      _textController.selection = TextSelection.collapsed(
        offset: _textController.text.length,
      );
    });
  }

  void _openReference(String reference) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BibleReferencePreviewSheet(
        reference: reference,
        version: widget.version,
        isDark: isDark,
      ),
    );
  }

  Future<void> _openResourceReference(String reference) async {
    final devotional = await ResourceLinkResolver.resolveDevotionalBook(
      reference,
    );
    if (!mounted) return;
    if (devotional != null) {
      final now = DateTime.now();
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (_) => DevotionalReaderScreen(
            bookId: devotional.id,
            bookTitle: devotional.title,
            coverImagePath: devotional.imagePath,
            monthIndex: now.month,
            monthName: _monthName(now.month),
            initialDay: 1,
          ),
        ),
      );
      return;
    }

    final egwBook = await ResourceLinkResolver.resolveEgwBook(reference);
    if (!mounted) return;
    if (egwBook != null) {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (_) => EGWBookDetailScreen(bookMeta: egwBook),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("This resource is not available in your library yet."),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.84,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.note_alt_outlined,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Bible Notes",
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          widget.showAllNotes
                              ? "All saved notes"
                              : widget.reference,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: "Note title",
                  prefixIcon: const Icon(Icons.title_rounded),
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              RuledNoteEditor(
                controller: _textController,
                focusNode: _noteFocusNode,
                hintText: "Write a note. Add references like John 3:16.",
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (_editingId != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _editingId = null;
                              _titleController.clear();
                              _textController.clear();
                            }),
                      child: const Text("Cancel"),
                    ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveCurrentNote,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _editingId == null
                                ? Icons.add_rounded
                                : Icons.check_rounded,
                          ),
                    label: Text(_editingId == null ? "Add Note" : "Save Note"),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: _loading
                    ? const AppSkeletonLoader(
                        layout: SkeletonLayout.list,
                        itemCount: 3,
                      )
                    : _notes.isEmpty
                    ? Center(
                        child: Text(
                          widget.showAllNotes
                              ? "No Bible notes yet."
                              : "No notes for this chapter yet.",
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: _notes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final note = _notes[index];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: colorScheme.outlineVariant.withValues(
                                  alpha: 0.8,
                                ),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  blurRadius: 10,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  note.title,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                if (note.reference.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    note.reference,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                LinedNoteSurface(
                                  child: LinkedBibleText(
                                    text: note.text,
                                    onReferenceTap: _openReference,
                                    onResourceTap: _openResourceReference,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Text(
                                      _formatNoteTime(note.updatedAt),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: "Edit",
                                      onPressed: _saving
                                          ? null
                                          : () => _editNote(note),
                                      icon: const Icon(Icons.edit_outlined),
                                    ),
                                    IconButton(
                                      tooltip: "Delete",
                                      onPressed: _saving
                                          ? null
                                          : () => _deleteNote(note),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                      ),
                                    ),
                                  ],
                                ),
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
    );
  }

  static String _formatNoteTime(DateTime value) {
    final now = DateTime.now();
    final local = value.toLocal();
    final sameDay =
        now.year == local.year &&
        now.month == local.month &&
        now.day == local.day;
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    if (sameDay) return "Today, $hour:$minute";
    return "${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}";
  }

  static String _monthName(int month) {
    const names = <String>[
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final index = (month - 1).clamp(0, names.length - 1).toInt();
    return names[index];
  }
}

class LinedNoteSurface extends StatelessWidget {
  final Widget child;
  static const double _lineHeight = 28;
  static const double _firstLineY = 32;

  const LinedNoteSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF18181C) : const Color(0xFFFFFCFF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _NotebookLinesPainter(
                  isDark: isDark,
                  firstLineY: _firstLineY,
                  lineHeight: _lineHeight,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 4, 12, 10),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

class RuledNoteEditor extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;

  const RuledNoteEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
  });

  @override
  State<RuledNoteEditor> createState() => _RuledNoteEditorState();
}

class _RuledNoteEditorState extends State<RuledNoteEditor> {
  static const double _fontSize = 16;
  static const double _lineHeight = 1.75;
  static const double _linePixels = _fontSize * _lineHeight;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant RuledNoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      fontSize: _fontSize,
      height: _lineHeight,
      color: colorScheme.onSurface,
    );

    return LinedNoteSurface(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: _linePixels * 4,
          maxHeight: _linePixels * 7,
        ),
        child: Stack(
          children: [
            if (widget.controller.text.isEmpty)
              IgnorePointer(
                child: Text(
                  widget.hintText,
                  strutStyle: const StrutStyle(
                    fontSize: _fontSize,
                    height: _lineHeight,
                    forceStrutHeight: true,
                  ),
                  style: textStyle.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.42),
                  ),
                ),
              ),
            EditableText(
              controller: widget.controller,
              focusNode: widget.focusNode,
              style: textStyle,
              strutStyle: const StrutStyle(
                fontSize: _fontSize,
                height: _lineHeight,
                forceStrutHeight: true,
              ),
              cursorColor: colorScheme.primary,
              backgroundCursorColor: colorScheme.onSurfaceVariant,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              minLines: 4,
              maxLines: 7,
              selectionColor: colorScheme.primary.withValues(alpha: 0.24),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotebookLinesPainter extends CustomPainter {
  final bool isDark;
  final double firstLineY;
  final double lineHeight;

  const _NotebookLinesPainter({
    required this.isDark,
    required this.firstLineY,
    required this.lineHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : const Color(0xFFE0E0E0)
      ..strokeWidth = 1;
    final marginPaint = Paint()
      ..color = isDark
          ? Colors.redAccent.withValues(alpha: 0.35)
          : const Color(0xFFFFB6C1)
      ..strokeWidth = 1;

    for (double y = firstLineY; y < size.height; y += lineHeight) {
      canvas.drawLine(
        Offset.zero.translate(0, y),
        Offset(size.width, y),
        linePaint,
      );
    }
    canvas.drawLine(const Offset(20, 0), Offset(20, size.height), marginPaint);
  }

  @override
  bool shouldRepaint(covariant _NotebookLinesPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.firstLineY != firstLineY ||
        oldDelegate.lineHeight != lineHeight;
  }
}

class LinkedBibleText extends StatefulWidget {
  final String text;
  final ValueChanged<String> onReferenceTap;
  final ValueChanged<String>? onResourceTap;

  const LinkedBibleText({
    super.key,
    required this.text,
    required this.onReferenceTap,
    this.onResourceTap,
  });

  @override
  State<LinkedBibleText> createState() => _LinkedBibleTextState();
}

class _LinkedBibleTextState extends State<LinkedBibleText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final linkColor = AppTokens.interactiveBlue(Theme.of(context).brightness);
    final baseStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      height: 1.75,
      fontSize: 16,
      color: colorScheme.onSurface,
    );
    final linkStyle = baseStyle?.copyWith(
      color: linkColor,
      fontWeight: FontWeight.w800,
      decoration: TextDecoration.underline,
      decorationColor: linkColor,
      decorationThickness: 1.6,
      backgroundColor: linkColor.withValues(alpha: isDark ? 0.16 : 0.10),
    );

    final links = _collectLinks();
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final link in links) {
      if (link.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, link.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          if (link.type == _LinkedNoteType.bible) {
            widget.onReferenceTap(link.reference);
          } else {
            widget.onResourceTap?.call(link.reference);
          }
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: widget.text.substring(link.start, link.end),
          style: linkStyle,
          recognizer: recognizer,
        ),
      );
      cursor = link.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }

    return RichText(
      strutStyle: const StrutStyle(
        fontSize: 16,
        height: 1.75,
        forceStrutHeight: true,
      ),
      text: TextSpan(style: baseStyle, children: spans),
    );
  }

  List<_LinkedNoteMatch> _collectLinks() {
    final links = <_LinkedNoteMatch>[];

    for (final match in BibleReferenceParser.referenceCandidateRegex.allMatches(
      widget.text,
    )) {
      final rawCandidate = match.group(1) ?? '';
      final candidate = rawCandidate.trim();
      final reference = BibleReferenceParser.extractFirstValidReference(
        candidate,
        BibleReferenceParser.resolveBookId,
      );
      if (reference == null || reference.trim().isEmpty) continue;

      final trimmedOffset = rawCandidate.indexOf(candidate);
      final groupStart = match.start + (trimmedOffset < 0 ? 0 : trimmedOffset);
      final innerMatch = RegExp(
        RegExp.escape(reference),
        caseSensitive: false,
      ).firstMatch(candidate);
      final linkStart = innerMatch == null
          ? groupStart
          : groupStart + innerMatch.start;
      final linkEnd = innerMatch == null
          ? groupStart + candidate.length
          : groupStart + innerMatch.end;
      if (linkStart < 0 || linkEnd <= linkStart) continue;

      links.add(
        _LinkedNoteMatch(
          start: linkStart,
          end: linkEnd.clamp(0, widget.text.length).toInt(),
          reference: reference,
          type: _LinkedNoteType.bible,
        ),
      );
    }

    if (widget.onResourceTap != null) {
      for (final match in ResourceLinkResolver.resourceCitationRegex.allMatches(
        widget.text,
      )) {
        final reference = (match.group(0) ?? '').trim();
        if (reference.isEmpty) continue;
        links.add(
          _LinkedNoteMatch(
            start: match.start,
            end: match.end,
            reference: reference,
            type: _LinkedNoteType.resource,
          ),
        );
      }
    }

    links.sort((a, b) {
      final startCompare = a.start.compareTo(b.start);
      if (startCompare != 0) return startCompare;
      return b.end.compareTo(a.end);
    });

    final filtered = <_LinkedNoteMatch>[];
    var cursor = 0;
    for (final link in links) {
      if (link.start < cursor) continue;
      filtered.add(link);
      cursor = link.end;
    }
    return filtered;
  }
}

enum _LinkedNoteType { bible, resource }

class _LinkedNoteMatch {
  final int start;
  final int end;
  final String reference;
  final _LinkedNoteType type;

  const _LinkedNoteMatch({
    required this.start,
    required this.end,
    required this.reference,
    required this.type,
  });
}

class BibleReferencePreviewSheet extends StatefulWidget {
  final String reference;
  final BibleVersion version;
  final bool isDark;

  const BibleReferencePreviewSheet({
    super.key,
    required this.reference,
    required this.version,
    required this.isDark,
  });

  @override
  State<BibleReferencePreviewSheet> createState() =>
      _BibleReferencePreviewSheetState();
}

class _BibleReferencePreviewSheetState
    extends State<BibleReferencePreviewSheet> {
  late BibleVersion _selectedVersion;
  late Future<String> _contentFuture;
  String _displayTitle = "";
  String _rawTextForCopy = "";

  @override
  void initState() {
    super.initState();
    _selectedVersion = widget.version;
    _contentFuture = _fetchFromApi(widget.reference);
  }

  Future<String> _fetchFromApi(String refString) async {
    try {
      final parsed = BibleReferenceParser.parse(
        refString,
        BibleReferenceParser.resolveBookId,
      );
      if (parsed.isEmpty) return "<i>Reference not found.</i>";

      final bookId = (parsed['bookId'] ?? '').toString();
      final chapter = parsed['chapter'] is int ? parsed['chapter'] as int : 1;
      final verseString = (parsed['verseString'] ?? '').toString();
      final fullName = BibleApiService.displayBookName(
        bookId,
        version: _selectedVersion,
      );
      if (mounted) {
        setState(() {
          _displayTitle = verseString.isEmpty
              ? "$fullName $chapter"
              : "$fullName $chapter:$verseString";
        });
      }

      final targetVerses = BibleReferenceParser.expandVerseString(verseString);
      final verses = await BibleApiService().fetchChapterVerses(
        "$bookId.$chapter",
        version: _selectedVersion,
      );
      if (verses.isEmpty) return "<i>No verses found.</i>";

      final buffer = StringBuffer();
      var foundAny = false;
      for (final verse in verses) {
        final verseNum =
            int.tryParse(
              (verse['number'] ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0;
        if (targetVerses.isEmpty || targetVerses.contains(verseNum)) {
          foundAny = true;
          buffer.write("<p><sup>$verseNum</sup> ${verse['text'] ?? ''}</p>");
        }
      }
      return foundAny ? buffer.toString() : "<i>Verses not found.</i>";
    } catch (e) {
      debugPrint("Bible note reference fetch error: $e");
      return "<i>Error loading content.</i>";
    }
  }

  String _bookIdFromTitle() {
    final parsed = BibleReferenceParser.parse(
      _displayTitle.isEmpty ? widget.reference : _displayTitle,
      BibleReferenceParser.resolveBookId,
    );
    return (parsed['bookId'] ?? '').toString();
  }

  int _chapterFromTitle() {
    final parsed = BibleReferenceParser.parse(
      _displayTitle.isEmpty ? widget.reference : _displayTitle,
      BibleReferenceParser.resolveBookId,
    );
    return parsed['chapter'] is int ? parsed['chapter'] as int : 1;
  }

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      height: MediaQuery.of(context).size.height * 0.65,
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF1E1E1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: widget.isDark ? Colors.white24 : Colors.black12,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayTitle.isEmpty
                            ? widget.reference
                            : _displayTitle,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Georgia',
                          color: widget.isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      Text(
                        "Sabbath School Bible",
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<BibleVersion>(
                  tooltip: "Switch Bible Version",
                  icon: Icon(
                    Icons.tune,
                    size: 22,
                    color: widget.isDark ? Colors.white70 : Colors.black54,
                  ),
                  onSelected: (version) {
                    setState(() {
                      _selectedVersion = version;
                      _contentFuture = _fetchFromApi(widget.reference);
                    });
                  },
                  itemBuilder: (context) => BibleVersion.values
                      .map(
                        (version) => PopupMenuItem<BibleVersion>(
                          value: version,
                          child: Row(
                            children: [
                              Expanded(child: Text(version.label)),
                              if (_selectedVersion == version)
                                Icon(
                                   Icons.check_circle,
                                   size: 18,
                                   color: widget.isDark
                                       ? appColors!.accent
                                       : const Color(0xFF7D2D3B),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_all_rounded, size: 22),
                  onPressed: () {
                    if (_rawTextForCopy.isEmpty) return;
                    Clipboard.setData(
                      ClipboardData(
                        text:
                            "${_displayTitle.isEmpty ? widget.reference : _displayTitle}\n\n$_rawTextForCopy\n\n${AppShareInfo.appLinkLine}",
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Verses copied"),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: FutureBuilder<String>(
              future: _contentFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const AppSkeletonLoader(
                    layout: SkeletonLayout.reader,
                    itemCount: 5,
                    padding: EdgeInsets.fromLTRB(24, 10, 24, 20),
                  );
                }

                final htmlData = snapshot.data ?? "";
                _rawTextForCopy = htmlData
                    .replaceAll(RegExp(r'<p>'), '\n')
                    .replaceAll(RegExp(r'<[^>]*>'), '')
                    .trim();

                return Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                        child: HtmlWidget(
                          htmlData,
                          textStyle: TextStyle(
                            fontSize: 20,
                            height: 1.5,
                            fontFamily: 'Georgia',
                            color: widget.isDark
                                ? Colors.grey[300]
                                : const Color(0xFF212121),
                          ),
                          customStylesBuilder: (element) {
                            if (element.localName == 'sup') {
                              return {
                                'color': '#7D2D3B',
                                'font-weight': 'bold',
                                'font-size': '0.7em',
                                'margin-right': '4px',
                              };
                            }
                            return null;
                          },
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.menu_book_rounded),
                          label: const Text("READ FULL CHAPTER"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.isDark
                                ? appColors!.surface
                                : const Color(0xFFF5F5F5),
                            foregroundColor: widget.isDark
                                ? Colors.white
                                : const Color(0xFF7D2D3B),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            final bookId = _bookIdFromTitle();
                            final chapter = _chapterFromTitle();
                            if (bookId.isEmpty) return;
                            Navigator.pop(context);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => BibleReaderScreen(
                                  chapterId: "$bookId.$chapter",
                                  reference:
                                      "${BibleApiService.displayBookName(bookId, version: _selectedVersion)} $chapter",
                                  targetVerse: 1,
                                  version: _selectedVersion,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
