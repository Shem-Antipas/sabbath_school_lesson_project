class EgwCoverResolver {
  static const Map<String, String> coversByBookId = {
    '20': 'assets/Images/egw/20_Counsels on Health.jpg',
    '21': 'assets/Images/egw/21_Counsels on Sabbath School Work.jpg',
    '25': 'assets/Images/egw/25_Country Living.jpg',
    '27': 'assets/Images/egw/27_Daughters of God.jpg',
    '30': 'assets/Images/egw/30_Evangelism.jpg',
    '31': 'assets/Images/egw/31_Faith and Works.jpg',
    '41': 'assets/Images/egw/41_Life Sketches of Ellen G. White.jpg',
    '42':
        'assets/Images/egw/42_Life Sketches of James White and Ellen G. White (1880 ed.).jpg',
    '43':
        'assets/Images/egw/43_Life Sketches of James White and Ellen G. White (1888 ed.).jpg',
    '77': 'assets/Images/egw/77_Mind_ Character_ and Personality_ vol. 1.jpg',
    '78': 'assets/Images/egw/78_Mind_ Character_ and Personality_ vol. 2.jpg',
    '87': 'assets/Images/egw/87_Prayer.jpg',
    '88': 'assets/Images/egw/PK.jpg',
    '133': 'assets/Images/egw/133_The Great Controversy (1888 ed.).jpg',
    '138': 'assets/Images/egw/138_The Sanctified Life.jpg',
    '145': 'assets/Images/egw/145_The Story of Redemption.jpg',
    '146': 'assets/Images/egw/146_The Truth About Angels.jpg',
    '384': 'assets/Images/egw/384_Counsels on Diet and Foods.jpg',
    '387': 'assets/Images/egw/387_The Health Food Ministry.jpg',
    '388': 'assets/Images/egw/388_Healthful Living.jpg',
    '390': 'assets/Images/egw/390_The Publishing Ministry.jpg',
    '1445': 'assets/Images/egw/1445_A Word to the Little Flock.jpg',
    '12320': 'assets/Images/egw/12320_The Great Hope (Condensed).jpg',
    '14648': 'assets/Images/egw/14648_The Three Angels_ Messages.jpg',
  };

  static String resolve({required String bookId, String? code}) {
    final normalizedId = bookId.trim();
    final exactCover = coversByBookId[normalizedId];
    if (exactCover != null) return exactCover;

    final normalizedCode = (code ?? '').trim();
    if (normalizedCode.isNotEmpty) {
      return 'assets/Images/egw/$normalizedCode.jpg';
    }

    return 'assets/Images/egw.png';
  }
}
