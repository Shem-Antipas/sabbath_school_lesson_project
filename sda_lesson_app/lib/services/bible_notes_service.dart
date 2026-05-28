import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_service.dart';

class BibleNote {
  final String id;
  final String title;
  final String text;
  final String chapterId;
  final String reference;
  final DateTime updatedAt;

  const BibleNote({
    required this.id,
    required this.title,
    required this.text,
    required this.chapterId,
    required this.reference,
    required this.updatedAt,
  });

  factory BibleNote.create({
    required String title,
    required String text,
    required String chapterId,
    required String reference,
  }) {
    final now = DateTime.now();
    return BibleNote(
      id: now.microsecondsSinceEpoch.toString(),
      title: title.trim().isEmpty ? reference : title.trim(),
      text: text.trim(),
      chapterId: chapterId,
      reference: reference,
      updatedAt: now,
    );
  }

  factory BibleNote.fromJson(
    Map<dynamic, dynamic> json, {
    required String fallbackChapterId,
    required String fallbackReference,
  }) {
    final text = (json['text'] ?? '').toString();
    final reference = (json['reference'] ?? fallbackReference).toString();
    return BibleNote(
      id: (json['id'] ?? DateTime.now().microsecondsSinceEpoch).toString(),
      title: (json['title'] ?? reference).toString().trim(),
      text: text,
      chapterId: (json['chapterId'] ?? fallbackChapterId).toString(),
      reference: reference,
      updatedAt:
          DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  BibleNote copyWith({
    String? title,
    String? text,
    String? chapterId,
    String? reference,
    DateTime? updatedAt,
  }) {
    return BibleNote(
      id: id,
      title: title ?? this.title,
      text: text ?? this.text,
      chapterId: chapterId ?? this.chapterId,
      reference: reference ?? this.reference,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'text': text,
      'chapterId': chapterId,
      'reference': reference,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }
}

class BibleNotesService {
  static const String preferencePrefix = 'bible_notes_';
  static const String generalChapterId = 'general';
  static const String generalReference = 'Bible Notes';

  static String keyForChapter(String chapterId) {
    return '$preferencePrefix$chapterId';
  }

  static Future<List<BibleNote>> loadNotesForChapter({
    required String chapterId,
    required String reference,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeNotes(
      prefs.getString(keyForChapter(chapterId)),
      fallbackChapterId: chapterId,
      fallbackReference: reference,
    );
  }

  static Future<List<BibleNote>> loadAllNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final notes = <BibleNote>[];
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(preferencePrefix)) continue;
      final chapterId = key.substring(preferencePrefix.length);
      final fallbackReference = chapterId == generalChapterId
          ? generalReference
          : chapterId.replaceAll('.', ' ');
      notes.addAll(
        _decodeNotes(
          prefs.getString(key),
          fallbackChapterId: chapterId,
          fallbackReference: fallbackReference,
        ),
      );
    }
    notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return notes;
  }

  static Future<void> saveNotesForChapter({
    required String chapterId,
    required String reference,
    required List<BibleNote> notes,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized =
        notes
            .where((note) => note.text.trim().isNotEmpty)
            .map(
              (note) => note.copyWith(
                chapterId: chapterId,
                reference: reference,
                title: note.title.trim().isEmpty ? reference : note.title,
                updatedAt: note.updatedAt,
              ),
            )
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    await prefs.setString(
      keyForChapter(chapterId),
      jsonEncode(normalized.map((note) => note.toJson()).toList()),
    );
    unawaited(
      SyncService.syncNow().catchError(
        (e) => debugPrint('Bible notes background sync error: $e'),
      ),
    );
  }

  static Future<void> upsertNote(BibleNote note) async {
    final notes = await loadNotesForChapter(
      chapterId: note.chapterId,
      reference: note.reference,
    );
    final index = notes.indexWhere((item) => item.id == note.id);
    if (index == -1) {
      notes.insert(0, note);
    } else {
      notes[index] = note;
    }
    await saveNotesForChapter(
      chapterId: note.chapterId,
      reference: note.reference,
      notes: notes,
    );
  }

  static Future<void> deleteNote(BibleNote note) async {
    final notes = await loadNotesForChapter(
      chapterId: note.chapterId,
      reference: note.reference,
    );
    notes.removeWhere((item) => item.id == note.id);
    await saveNotesForChapter(
      chapterId: note.chapterId,
      reference: note.reference,
      notes: notes,
    );
  }

  static List<BibleNote> _decodeNotes(
    String? raw, {
    required String fallbackChapterId,
    required String fallbackReference,
  }) {
    if (raw == null || raw.trim().isEmpty) return <BibleNote>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <BibleNote>[];
      final notes = decoded
          .whereType<Map>()
          .map(
            (item) => BibleNote.fromJson(
              item,
              fallbackChapterId: fallbackChapterId,
              fallbackReference: fallbackReference,
            ),
          )
          .where((note) => note.text.trim().isNotEmpty)
          .toList();
      notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return notes;
    } catch (e) {
      debugPrint('Bible notes decode error: $e');
      return <BibleNote>[];
    }
  }
}
