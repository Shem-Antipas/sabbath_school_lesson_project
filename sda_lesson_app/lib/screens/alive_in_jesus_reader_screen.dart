import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/data_providers.dart';
import '../models/lesson_content.dart';

class AliveInJesusReaderScreen extends ConsumerStatefulWidget {
  final String lessonId;
  final String title;
  final String? pdfUrl;

  const AliveInJesusReaderScreen({
    super.key,
    required this.lessonId,
    required this.title,
    this.pdfUrl,
  });

  @override
  ConsumerState<AliveInJesusReaderScreen> createState() => _AliveInJesusReaderScreenState();
}

class _AliveInJesusReaderScreenState extends ConsumerState<AliveInJesusReaderScreen> {
  bool _forcePdfMode = false;

  @override
  Widget build(BuildContext context) {
    // 1. If PDF is forced or passed explicitly, show it
    if (_forcePdfMode || (widget.lessonId.isEmpty && widget.pdfUrl != null)) {
      return _buildPdfViewer(widget.pdfUrl ?? "");
    }

    final asyncContent = ref.watch(lessonContentProvider(widget.lessonId));
    const primaryColor = Color(0xFF06275C);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          asyncContent.maybeWhen(
            data: (content) {
              final hasPdf = (content.pdf != null && content.pdf!.isNotEmpty) || 
                             (widget.pdfUrl != null && widget.pdfUrl!.isNotEmpty);
              if (hasPdf) {
                return IconButton(
                  icon: const Icon(Icons.picture_as_pdf),
                  tooltip: "View Original PDF",
                  onPressed: () => setState(() => _forcePdfMode = true),
                );
              }
              return const SizedBox.shrink();
            },
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: asyncContent.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text("Error: $err")),
        data: (content) {
          // 1. Identify what data we actually have from the parser
          final bool hasDays = content.days != null && content.days!.isNotEmpty;
          final bool hasText = content.content != null && content.content!.trim().isNotEmpty;
          final bool hasPdf = content.pdf != null && content.pdf!.startsWith('http');

          // ✅ PRIORITY 1: Table of Contents (TOC)
          // If the lesson has sub-sections (Day 1, Day 2, etc.), show the list first.
          // This fixes the "No days found" error in Beginner/Primary guides.
          if (hasDays) {
            return _buildTableOfContents(context, content.days!, primaryColor);
          }

          // ✅ PRIORITY 2: Native Text Content
          // If there is no list, but there is a story/text, show the reader view.
          if (hasText) {
            return _buildReaderView(content, primaryColor);
          }

          // ✅ PRIORITY 3: PDF Fallback
          // If no text or list exists, auto-load the PDF if the URL is valid.
          // This prevents trying to load internal IDs which causes the "Could not load PDF" error.
          if (hasPdf) {
            return _buildPdfViewer(content.pdf!);
          } else if (widget.pdfUrl != null && widget.pdfUrl!.startsWith('http')) {
             return _buildPdfViewer(widget.pdfUrl!);
          }

          // 4. Truly empty state
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.article_outlined, size: 64, color: Colors.grey[300]),
                const SizedBox(height: 16),
                const Text(
                  "No readable content found.", 
                  style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w500)
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // --- VIEW: READER (HTML Content) ---
  Widget _buildReaderView(LessonContent content, Color primaryColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 50),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (content.cover != null && content.cover!.startsWith('http'))
            CachedNetworkImage(
              imageUrl: content.cover!,
              width: double.infinity,
              height: 220,
              fit: BoxFit.cover,
              placeholder: (c, u) => Container(color: Colors.grey[200]),
              errorWidget: (c, u, e) => const SizedBox.shrink(),
            ),
            
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24),
            child: Column(
              children: [
                Text(
                  content.title ?? widget.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24, 
                    fontWeight: FontWeight.bold, 
                    fontFamily: 'Serif', 
                    color: Color(0xFF2C3E50)
                  ),
                ),
                const SizedBox(height: 10),
                if (content.date != null && content.date!.isNotEmpty)
                  Text(content.date!, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                
                const Divider(height: 30),

                Html(
                  data: content.content ?? "",
                  style: {
                    "body": Style(
                      fontSize: FontSize(18.0),
                      lineHeight: const LineHeight(1.6),
                      color: Colors.black87,
                      padding: HtmlPaddings.zero,
                      margin: Margins.zero,
                    ),
                    "h1": Style(color: primaryColor, fontSize: FontSize(22)),
                    "h2": Style(color: primaryColor, fontSize: FontSize(20), margin: Margins.only(top: 20)),
                    "blockquote": Style(
                      backgroundColor: Colors.grey[100], 
                      padding: HtmlPaddings.all(12),
                      border: Border(left: BorderSide(color: primaryColor, width: 4)),
                    ),
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- VIEW: TABLE OF CONTENTS ---
  Widget _buildTableOfContents(BuildContext context, List<Day> sections, Color primaryColor) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 10),
      itemCount: sections.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final section = sections[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: primaryColor.withOpacity(0.1),
            child: Text("${index + 1}", style: TextStyle(color: primaryColor, fontWeight: FontWeight.bold)),
          ),
          title: Text(section.title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: (section.date.isNotEmpty) ? Text(section.date) : null,
          trailing: const Icon(Icons.arrow_forward_ios, size: 14),
          onTap: () {
            // ✅ IMPROVED RECURSION LOGIC
            String targetId = section.id;
            // Only append if it's not already a full path
            if (!targetId.contains('/') || targetId.length < 5) {
              targetId = "${widget.lessonId}/${section.id}";
            }
            
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => AliveInJesusReaderScreen(
                  lessonId: targetId, 
                  title: section.title
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- VIEW: PDF VIEWER ---
  Widget _buildPdfViewer(String url) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 16)),
        backgroundColor: const Color(0xFF06275C),
        foregroundColor: Colors.white,
        actions: [
           if (_forcePdfMode)
             TextButton.icon(
               icon: const Icon(Icons.article, color: Colors.white),
               label: const Text("Read Text", style: TextStyle(color: Colors.white)),
               onPressed: () => setState(() => _forcePdfMode = false),
             ),
        ],
      ),
      body: const PDF(
        enableSwipe: true,
        swipeHorizontal: false,
        autoSpacing: true,
        pageFling: true,
      ).cachedFromUrl(
        url,
        placeholder: (progress) => Center(child: Text('Loading PDF: $progress%')),
        errorWidget: (error) => const Center(child: Text("Could not load PDF.")),
      ),
    );
  }
}