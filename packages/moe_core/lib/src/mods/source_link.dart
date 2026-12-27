/// Where an installed mod came from: a mod source (such as GameBanana) and
/// the item there. Stored in the mod's `.mmm.json` sidecar as `source`, and
/// used for update checks and "open page".
final class SourceLink {
  const SourceLink({
    required this.sourceId,
    required this.itemId,
    this.fileId,
    this.updatedAt,
  });

  /// The source's id, e.g. `gamebanana`.
  final String sourceId;

  /// The item's id at the source, e.g. `527697`.
  final String itemId;

  /// The file that was installed, if known.
  final String? fileId;

  /// When the item was last updated at the source, as the source reported
  /// it when this copy was installed (or linked). An update check compares
  /// the source's current value against this. Null: unknown.
  final DateTime? updatedAt;

  SourceLink withUpdatedAt(DateTime? at, {String? fileId}) => SourceLink(
    sourceId: sourceId,
    itemId: itemId,
    fileId: fileId ?? this.fileId,
    updatedAt: at,
  );

  Map<String, Object?> toJson() => {
    'id': sourceId,
    'item': itemId,
    'file': ?fileId,
    if (updatedAt case final at?) 'updatedAt': at.toUtc().toIso8601String(),
  };

  /// Null if [json] is not a valid link.
  static SourceLink? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final item = json['item'];
    if (id is! String || id.isEmpty) return null;
    final itemId = switch (item) {
      String s when s.isNotEmpty => s,
      int n => '$n',
      _ => null,
    };
    if (itemId == null) return null;
    final file = json['file'];
    final at = json['updatedAt'];
    return SourceLink(
      sourceId: id,
      itemId: itemId,
      fileId: switch (file) {
        String s when s.isNotEmpty => s,
        int n => '$n',
        _ => null,
      },
      updatedAt: at is String ? DateTime.tryParse(at) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SourceLink &&
      other.sourceId == sourceId &&
      other.itemId == itemId &&
      other.fileId == fileId &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(sourceId, itemId, fileId, updatedAt);

  @override
  String toString() => '$sourceId:$itemId';
}
