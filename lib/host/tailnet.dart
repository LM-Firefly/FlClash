import 'dart:convert';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';

import 'generated/host_api.dart';
import 'host_client.dart';

export 'generated/host_api.dart' show HostApi, MeshLoginBy, TailnetQuestion;

extension TailnetCommands on HostClient {
  /// Changes nothing while it answers a question, nor where the tailnet is no
  /// longer as [seen].
  Future<TailnetQuestion?> setTailnet(
    Tailscale seen,
    Tailscale next, {
    TailnetQuestion? agreed,
  }) {
    final held = seen.toJson();
    final set = {
      for (final MapEntry(:key, :value) in next.toJson().entries)
        if (json.encode(value) != json.encode(held[key])) key: value,
    };
    return _change(seen, TailnetChangeWhatSet(value: set), agreed);
  }

  Future<TailnetQuestion?> setTailnetDialer(
    Tailscale seen,
    Profile profile,
    String? name, {
    TailnetQuestion? agreed,
  }) {
    final dialer = TailnetDialer(
      profile: profile.id,
      seen: profile.overrides.tailscaleDialerProxy,
      name: name,
    );
    return _change(seen, TailnetChangeWhatDialer(value: dialer), agreed);
  }

  Future<TailnetQuestion?> _change(
    Tailscale seen,
    TailnetChangeWhat what,
    TailnetQuestion? agreed,
  ) async {
    final call = HostApi.tailnetChange(seen: seen, what: what, agreed: agreed);
    return (await send(call)).question;
  }

  /// False when the node or [peer] is no longer as the user saw it.
  Future<bool> setTailnetExit(
    Tailscale seen,
    MeshStatus status,
    MeshPeer? peer,
  ) => send(
    HostApi.tailnetSetExit(
      seen: seen,
      node: [status.name, status.own?.id],
      peer: peer == null
          ? null
          : ExitPeer(id: peer.id, addr: peer.addrs.firstOrNull ?? ''),
    ),
  );
}
