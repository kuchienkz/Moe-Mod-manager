/// Wire protocol version. Bump on breaking changes; both sides refuse a
/// `hello` with a different major version.
const protocolVersion = 1;

/// Message type ids.
abstract final class MessageType {
  // Session.
  static const challenge = 'challenge'; // desktop -> mobile, first message
  static const hello = 'hello'; // mobile -> desktop
  static const welcome = 'welcome'; // desktop -> mobile
  static const ping = 'ping';
  static const pong = 'pong';

  // State (desktop -> mobile).
  static const snapshot = 'state.snapshot';
  static const patch = 'state.patch';
  static const resync = 'state.resync'; // mobile -> desktop

  // Commands.
  static const commandBatch = 'cmd.batch'; // mobile -> desktop
  static const commandResults = 'cmd.results'; // desktop -> mobile

  // Events (desktop -> mobile).
  static const event = 'event';

  static const error = 'error';
}

/// Every message on the socket is one JSON object in this envelope.
final class Envelope {
  const Envelope({
    required this.type,
    required this.id,
    this.replyTo,
    this.payload = const {},
    this.version = protocolVersion,
  });

  final int version;
  final String type;

  /// Unique per message (UUID).
  final String id;

  /// [id] of the message this answers, if any.
  final String? replyTo;

  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => {
    'v': version,
    't': type,
    'id': id,
    if (replyTo != null) 're': replyTo,
    'p': payload,
  };

  factory Envelope.fromJson(Map<String, Object?> json) => Envelope(
    version: json['v']! as int,
    type: json['t']! as String,
    id: json['id']! as String,
    replyTo: json['re'] as String?,
    payload: (json['p'] as Map<String, Object?>?) ?? const {},
  );
}
