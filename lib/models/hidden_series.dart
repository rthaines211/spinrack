/// A series the user hid in LCS, as the server lists it.
class HiddenSeriesEntry {
  final String id;
  final String name;
  final String? publisher;
  final int? year;
  final int issueCount;

  const HiddenSeriesEntry({
    required this.id,
    required this.name,
    this.publisher,
    this.year,
    this.issueCount = 0,
  });

  factory HiddenSeriesEntry.fromJson(Map<String, dynamic> json) =>
      HiddenSeriesEntry(
        id: json['id'] as String,
        name: json['name'] as String,
        publisher: json['publisher'] as String?,
        year: switch (json['year']) { final int y && > 0 => y, _ => null },
        issueCount: json['issue_count'] as int? ?? 0,
      );

  /// "Image Comics, 2012, 54 issues", with what is known of it.
  String get line => [
        if (publisher?.isNotEmpty ?? false) publisher!,
        if (year != null) '$year',
        issueCount == 1 ? '1 issue' : '$issueCount issues',
      ].join(', ');
}
