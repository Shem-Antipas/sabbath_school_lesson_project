import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/data_providers.dart';
import 'alive_in_jesus_reader_screen.dart'; 

class AliveInJesusDetailScreen extends ConsumerWidget {
  final Map<String, dynamic> guideData;

  const AliveInJesusDetailScreen({
    super.key,
    required this.guideData,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 1. Standardize the ID for the detailed API fetch
    final String rawId = guideData['id'].toString();
    final String cleanId = rawId.startsWith('en/') ? rawId.substring(3) : rawId;
    
    final title = guideData['title'] ?? 'Study Guide';
    final cover = guideData['cover'] ?? guideData['fullCoverUrl'] ?? '';
    
    // 2. Watch the specific details provider
    final asyncData = ref.watch(aliveInJesusDetailsProvider(cleanId));
    const primaryColor = Color(0xFF06275C);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: asyncData.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => _buildSingleResourceFallback(context, primaryColor, title, cover),
        data: (details) {
          final lessons = details?['lessons'] as List? ?? [];
          final quarterly = details?['quarterly'] ?? guideData;
          final description = quarterly['description'] ?? '';

          if (lessons.isEmpty) {
            return _buildSingleResourceFallback(context, primaryColor, title, cover);
          }

          return CustomScrollView(
            slivers: [
              // ✅ HEADER: About This Guide (Thumbnail + Description)
              _buildAboutHeader(cover, description),

              // ✅ LIST VIEW: Forced vertical numbered list for all children categories
              _buildForcedVerticalList(context, lessons, cleanId, primaryColor),
            ],
          );
        },
      ),
    );
  }

  // --- 1. HEADER: Matches Screenshot 16.59.12 Exactly ---
  Widget _buildAboutHeader(String url, String desc) {
    return SliverToBoxAdapter(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: url, 
                width: 100, 
                height: 140, 
                fit: BoxFit.cover,
                errorWidget: (c, u, e) => Container(color: Colors.grey[200], child: const Icon(Icons.book)),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("ABOUT THIS GUIDE", 
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 1.0)),
                  const SizedBox(height: 8),
                  Text(
                    desc.isEmpty ? "No description available." : desc, 
                    maxLines: 8, 
                    overflow: TextOverflow.ellipsis, 
                    style: const TextStyle(color: Colors.black87, height: 1.4, fontSize: 14),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- 2. LIST VIEW: Numbered sections with subtitles ---
  Widget _buildForcedVerticalList(BuildContext context, List lessons, String cleanId, Color primaryColor) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final lesson = lessons[index];
          final lessonTitle = lesson['title'] ?? 'Lesson ${index + 1}';
          final date = lesson['start_date'] ?? lesson['date'] ?? '';

          return Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                // Grey numbered avatar
                leading: CircleAvatar(
                  backgroundColor: Colors.grey[200],
                  child: Text("${index + 1}", 
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                ),
                title: Text(lessonTitle, 
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                // Date subtitle
                subtitle: date.isNotEmpty ? Text(date, style: const TextStyle(color: Colors.grey)) : null,
                trailing: const Icon(Icons.chevron_right, size: 20, color: Colors.grey),
                onTap: () {
                  // Direct 3-segment ID construction
                  final String finalLessonId = "en/$cleanId/${lesson['id']}";
                  
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => AliveInJesusReaderScreen(
                        lessonId: finalLessonId,
                        title: lessonTitle,
                      ),
                    ),
                  );
                },
              ),
              const Divider(height: 1, indent: 70), // Aligned with text
            ],
          );
        },
        childCount: lessons.length,
      ),
    );
  }

  Widget _buildSingleResourceFallback(BuildContext context, Color color, String title, String cover) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CachedNetworkImage(imageUrl: cover, height: 200),
          const SizedBox(height: 20),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 20),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: color),
            onPressed: () => Navigator.push(
              context, 
              MaterialPageRoute(builder: (_) => AliveInJesusReaderScreen(lessonId: guideData['id'], title: title))
            ),
            child: const Text("OPEN RESOURCE", style: TextStyle(color: Colors.white)),
          )
        ],
      ),
    );
  }
}