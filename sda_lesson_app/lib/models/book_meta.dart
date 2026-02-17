class BookMeta {
  final String id;
  final String title;
  final String author;
  final String coverImage;
  final String filePath;
  final List<String> tags;

  BookMeta({
    required this.id,
    required this.title,
    required this.author,
    required this.coverImage,
    required this.filePath,
    this.tags = const [],
  });

  factory BookMeta.fromJson(Map<String, dynamic> json) {
    return BookMeta(
      id: json['id'],
      title: json['title'],
      author: json['author'],
      coverImage: json['cover_image'],
      filePath: json['file_path'],
      tags: (json['tags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ?? 
          [],
    );
  }
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'author': author,
      'coverImage': coverImage,
      'filePath': filePath,
      'tags': tags, // ✅ Include in JSON
    };
  }
}
