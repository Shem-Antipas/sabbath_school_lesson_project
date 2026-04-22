import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/data_providers.dart';
import 'reader_screen.dart';
import '../services/analytics_service.dart';
import '../widgets/skeleton_loader.dart';
import '../widgets/app_ui.dart';
import '../theme/app_theme.dart';

class LessonListScreen extends ConsumerWidget {
  final String quarterlyId;
  final String quarterlyTitle;

  const LessonListScreen({
    super.key,
    required this.quarterlyId,
    required this.quarterlyTitle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncLessons = ref.watch(lessonsProvider(quarterlyId));

    return Scaffold(
      appBar: buildStandardAppBar(
        context: context,
        title: Text(quarterlyTitle),
      ),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1200),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceLg),
          child: asyncLessons.when(
            data: (lessons) {
              // Fallback image if a specific lesson has no cover
              final String rawQuarterlyCover =
                  "https://sabbath-school.adventech.io/api/v1/en/quarterlies/$quarterlyId/cover.png";

              return GridView.builder(
                padding: const EdgeInsets.symmetric(vertical: 30),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 280,
                  crossAxisSpacing: 20,
                  mainAxisSpacing: 20,
                  childAspectRatio: AppGridSpecs.contentCardAspectRatio,
                ),
                itemCount: lessons.length,
                itemBuilder: (context, index) {
                  final lesson = lessons[index];

                  // --- IMAGE LOGIC ---
                  String imageUrl = lesson.cover ?? rawQuarterlyCover;

                  if (!imageUrl.startsWith('http')) {
                    imageUrl =
                        "https://sabbath-school.adventech.io/api/v1/en/quarterlies/$quarterlyId/lessons/${lesson.id}/cover.png";
                  }

                  return _buildLessonCard(context, lesson, imageUrl, index);
                },
              );
            },
            loading: () =>
                const AppSkeletonLoader(layout: SkeletonLayout.cards),
            error: (err, stack) => AppEmptyState(
              icon: Icons.cloud_off_rounded,
              title: "Connection Lost",
              subtitle:
                  "We couldn't load lessons right now. Check your internet and try again.",
              ctaLabel: "Try Again",
              onPressed: () => ref.invalidate(lessonsProvider(quarterlyId)),
            ),
          ),
        ),
      ),
    );
  }

  // --- REUSABLE COMPACT TILE UI ---
  Widget _buildLessonCard(
    BuildContext context,
    dynamic lesson,
    String imageUrl,
    int index,
  ) {
    return Semantics(
      button: true,
      label: "Open ${lesson.title ?? "Lesson ${index + 1}"}",
      child: InkWell(
        onTap: () {
          AnalyticsService().logReadLesson(
            lessonTitle: lesson.title ?? "Lesson ${index + 1}",
            date: quarterlyId,
          );

          final String lessonId = (lesson.id ?? "${index + 1}").padLeft(2, '0');
          final String cleanQId = quarterlyId.contains('/')
              ? quarterlyId.split('/').last
              : quarterlyId;
          final String finalIndex = "en/$cleanQId/$lessonId/01";

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ReaderScreen(
                lessonIndex: finalIndex,
                lessonTitle: lesson.title ?? "Lesson ${index + 1}",
              ),
            ),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                Positioned.fill(
                  child: AppNetworkCoverImage(
                    imageUrl: imageUrl,
                    borderRadius: BorderRadius.zero,
                    fallback: Container(
                      color: Colors.blueGrey[900],
                      child: const Icon(
                        Icons.broken_image,
                        color: Colors.white24,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.4, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.9),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          "LESSON ${index + 1}",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        lesson.title ?? "Lesson",
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          height: 1.2,
                        ),
                      ),
                    ],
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
