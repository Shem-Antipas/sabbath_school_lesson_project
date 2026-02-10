import 'dart:math'; // Required for Random if needed

class DailyVerse {
  final String text;
  final String reference;

  const DailyVerse({required this.text, required this.reference});
}

class DailyVerseService {
  // --- 1. VERSE LIBRARY ---
  static final List<DailyVerse> _allVerses = [
    const DailyVerse(
      text: "Have I not commanded thee? Be strong and of a good courage.",
      reference: "Joshua 1:9",
    ),
    const DailyVerse(
      text: "In the beginning God created the heavens and the earth.",
      reference: "Genesis 1:1",
    ),
    const DailyVerse(
      text: "The Lord shall fight for you, and ye shall hold your peace.",
      reference: "Exodus 14:14",
    ),
    const DailyVerse(
      text: "The Lord bless thee, and keep thee.",
      reference: "Numbers 6:24",
    ),
    const DailyVerse(
      text: "Trust in the Lord with all thine heart; and lean not unto thine own understanding.",
      reference: "Proverbs 3:5",
    ),
    const DailyVerse(
      text: "Thy word is a lamp unto my feet, and a light unto my path.",
      reference: "Psalms 119:105",
    ),
    const DailyVerse(
      text: "The Lord is my shepherd; I shall not want.",
      reference: "Psalms 23:1",
    ),
    const DailyVerse(
      text: "A friend loveth at all times, and a brother is born for adversity.",
      reference: "Proverbs 17:17",
    ),
    const DailyVerse(
      text: "But they that wait upon the Lord shall renew their strength.",
      reference: "Isaiah 40:31",
    ),
    const DailyVerse(
      text: "For I know the thoughts that I think toward you, saith the Lord, thoughts of peace, and not of evil.",
      reference: "Jeremiah 29:11",
    ),
    const DailyVerse(
      text: "The Lord is good, a strong hold in the day of trouble.",
      reference: "Nahum 1:7",
    ),
    const DailyVerse(
      text: "For God so loved the world, that he gave his only begotten Son.",
      reference: "John 3:16",
    ),
    const DailyVerse(
      text: "Come unto me, all ye that labour and are heavy laden, and I will give you rest.",
      reference: "Matthew 11:28",
    ),
    const DailyVerse(
      text: "I am the way, the truth, and the life: no man cometh unto the Father, but by me.",
      reference: "John 14:6",
    ),
    const DailyVerse(
      text: "I can do all things through Christ which strengtheneth me.",
      reference: "Philippians 4:13",
    ),
    const DailyVerse(
      text: "And we know that all things work together for good to them that love God.",
      reference: "Romans 8:28",
    ),
    const DailyVerse(
      text: "If we confess our sins, he is faithful and just to forgive us our sins.",
      reference: "1 John 1:9",
    ),
    const DailyVerse(
      text: "Be careful for nothing; but in everything by prayer and supplication with thanksgiving let your requests be made known unto God.",
      reference: "Philippians 4:6",
    ),
    const DailyVerse(
      text: "For by grace are ye saved through faith; and that not of yourselves: it is the gift of God.",
      reference: "Ephesians 2:8",
    ),
    const DailyVerse(
      text: "Let the word of Christ dwell in you richly in all wisdom.",
      reference: "Colossians 3:16",
    ),
    const DailyVerse(
      text: "Behold, I stand at the door, and knock.",
      reference: "Revelation 3:20",
    ),
  ];

  // --- 2. CALCULATED GETTER (Stateless & Robust) ---
  static Future<DailyVerse> getTodayVerse() async {
    // We don't need SharedPreferences anymore for the basic logic.
    // We calculate the index based on the "Day of the Year".
    
    final DateTime now = DateTime.now();
    
    // Pick a fixed start date (Epoch). This ensures the math is consistent for everyone.
    final DateTime epoch = DateTime(2024, 1, 1); 
    
    // Calculate how many days have passed since our start date
    final int daysPassed = now.difference(epoch).inDays;

    // Use Modulo (%) operator. 
    // This loops the list automatically. 
    // e.g. If daysPassed is 22 and list length is 21, it returns index 1.
    int index = daysPassed.abs() % _allVerses.length;

    return _allVerses[index];
  }

  // --- ALTERNATIVE: RANDOM ON EVERY REFRESH ---
  // Use this method instead if you want a new verse *every time the app opens* // regardless of the date.
  static Future<DailyVerse> getRandomVerse() async {
    final random = Random();
    int index = random.nextInt(_allVerses.length);
    return _allVerses[index];
  }

  // --- 3. PLACEHOLDER ---
  static DailyVerse getPlaceholderVerse() {
    return _allVerses[0];
  }
}