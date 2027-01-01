/// What the reader chose for a series, kept in LCS: the direction its pages turn
/// and how many stars it has. Every device of theirs gets it.
class SeriesReading {
  /// 'rtl', 'ltr', or '' when nobody chose.
  final String direction;

  /// 1 to 5; 0 is none.
  final int stars;
  const SeriesReading({this.direction = '', this.stars = 0});

  factory SeriesReading.fromJson(Map<String, dynamic> j) => SeriesReading(
      direction: j['direction'] as String? ?? '',
      stars: (j['stars'] as int? ?? 0).clamp(0, 5));

  Map<String, dynamic> toJson() => {
        if (direction.isNotEmpty) 'direction': direction,
        if (stars > 0) 'stars': stars,
      };

  SeriesReading copyWith({String? direction, int? stars}) => SeriesReading(
      direction: direction ?? this.direction, stars: stars ?? this.stars);

  @override
  bool operator ==(Object other) =>
      other is SeriesReading &&
      other.direction == direction &&
      other.stars == stars;

  @override
  int get hashCode => Object.hash(direction, stars);
}
