import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:moe_sync/client.dart';
import 'package:nsd/nsd.dart' as nsd;

/// Looks for the PC with [pcId] on the network (mDNS) for up to [wait];
/// returns the addresses it announces. Empty if not found or if the
/// platform cannot search.
Future<List<String>> findPcOnNetwork(
  String pcId, {
  Duration wait = const Duration(seconds: 5),
}) async {
  nsd.Discovery? discovery;
  final found = Completer<List<String>>();
  try {
    discovery = await nsd.startDiscovery(discoveryServiceType);
    void check() {
      for (final s in discovery!.services) {
        final txt = s.txt ?? const {};
        final id = txt[discoveryIdKey];
        if (id == null || utf8.decode(id, allowMalformed: true) != pcId) {
          continue;
        }
        final ips = txt[discoveryAddressesKey];
        final hosts = <String>{
          if (ips != null)
            for (final h in utf8.decode(ips, allowMalformed: true).split(','))
              if (h.trim().isNotEmpty) h.trim(),
          for (final a in s.addresses ?? const <InternetAddress>[])
            if (a.type == InternetAddressType.IPv4) a.address,
          ?s.host,
        };
        if (hosts.isNotEmpty && !found.isCompleted) {
          found.complete(hosts.toList());
        }
      }
    }

    discovery.addListener(check);
    check();
    return await found.future.timeout(wait, onTimeout: () => const []);
  } catch (_) {
    return const [];
  } finally {
    if (discovery != null) {
      try {
        await nsd.stopDiscovery(discovery);
      } catch (_) {
        // Already stopped.
      }
    }
  }
}
