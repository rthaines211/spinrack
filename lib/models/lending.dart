/// A collection lent for a week with a guest code (`GET /lending`).
class Lending {
  final String id, collection;
  final int collectionId;
  final DateTime endsAt;

  /// A device has it. Before that the code ends at [useBy].
  final bool used;
  final DateTime? useBy;

  /// The device's name, when it said one.
  final String device;
  const Lending(
      {required this.id,
      required this.collectionId,
      required this.collection,
      required this.endsAt,
      this.used = false,
      this.useBy,
      this.device = ''});

  factory Lending.fromJson(Map<String, dynamic> j) => Lending(
      id: j['id'] as String,
      collectionId: j['collection_id'] as int,
      collection: j['collection'] as String? ?? '',
      endsAt: DateTime.parse(j['ends_at'] as String).toLocal(),
      used: j['used'] as bool? ?? false,
      useBy: DateTime.tryParse(j['use_by'] as String? ?? '')?.toLocal(),
      device: j['device'] as String? ?? '');
}
