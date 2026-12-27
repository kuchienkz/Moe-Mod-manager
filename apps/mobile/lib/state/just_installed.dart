import 'package:moe_protocol/moe_protocol.dart';

/// An install sent from here that the PC just finished.
final class JustInstalled {
  const JustInstalled({
    required this.gameId,
    required this.jobId,
    required this.title,
    required this.modIds,
    this.message,
  });

  final String gameId;
  final String jobId;
  final String title;
  final String? message;

  /// The mods it put in, to turn on with "Apply now".
  final List<String> modIds;

  String get key => '$gameId/$jobId';
}

/// Spots installs that finish while we watch. Installs already finished
/// when a game first shows up (at start, after pairing) are old news.
final class JustInstalledTracker {
  final _games = <String>{};
  final _seen = <String>{};

  /// The installs that finished since the last call, oldest first.
  List<JustInstalled> update(LibrarySnapshot? mirror) {
    if (mirror == null) return const [];
    final fresh = <JustInstalled>[];
    for (final MapEntry(key: gameId, value: game) in mirror.games.entries) {
      final known = _games.add(gameId) == false;
      // The PC lists the newest first.
      for (final j in game.installs.reversed) {
        if (j.state != RemoteInstallState.done) continue;
        if (!_seen.add('$gameId/${j.id}') || !known) continue;
        fresh.add(
          JustInstalled(
            gameId: gameId,
            jobId: j.id,
            title: j.title,
            message: j.message,
            modIds: j.modIds,
          ),
        );
      }
    }
    return fresh;
  }
}
