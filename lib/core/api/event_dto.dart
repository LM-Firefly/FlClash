part of 'dto.dart';

@immutable
sealed class CoreEventDto {
  const CoreEventDto();

  factory CoreEventDto.fromJson(JsonMap json) => switch (json['type']) {
    'resourceUpdate' => ResourceUpdateEvent.fromJson(json),
    'dialerLoop' => DialerLoopEvent(json['name'] as String),
    'scriptNotification' => ScriptNotificationEvent.fromJson(json),
    'delay' => DelayEvent(
      Delay(
        name: json['name'] as String,
        url: json['url'] as String,
        value: json['value'] as int,
      ),
    ),
    _ => const UnknownCoreEvent(),
  };
}

enum ResourceKind { proxyProvider, ruleProvider, geo, mitmModule }

enum ResourcePhase { updating, updated, unchanged, failed }

const resourceSuperseded = 'superseded';

final class ResourceUpdateEvent extends CoreEventDto {
  final ResourceKind kind;
  final String name;
  final ResourcePhase phase;
  final String error;

  const ResourceUpdateEvent({
    required this.kind,
    required this.name,
    required this.phase,
    this.error = '',
  });

  static CoreEventDto fromJson(JsonMap json) {
    final kind = ResourceKind.values.asNameMap()[json['kind']];
    final phase = ResourcePhase.values.asNameMap()[json['phase']];
    if (kind == null || phase == null) {
      return const UnknownCoreEvent();
    }
    return ResourceUpdateEvent(
      kind: kind,
      name: json['name'] as String,
      phase: phase,
      error: json['error'] as String? ?? '',
    );
  }
}

final class DialerLoopEvent extends CoreEventDto {
  final String name;

  const DialerLoopEvent(this.name);
}

/// What a MITM script posted with `$notification.post`.
final class ScriptNotificationEvent extends CoreEventDto {
  final String script;
  final String title;
  final String subtitle;
  final String body;
  final String url;

  const ScriptNotificationEvent({
    required this.script,
    required this.title,
    this.subtitle = '',
    this.body = '',
    this.url = '',
  });

  factory ScriptNotificationEvent.fromJson(JsonMap json) =>
      ScriptNotificationEvent(
        script: json['script'] as String,
        title: json['title'] as String,
        subtitle: json['subtitle'] as String? ?? '',
        body: json['body'] as String? ?? '',
        url: json['url'] as String? ?? '',
      );

  String get text =>
      [title, subtitle, body].where((part) => part.isNotEmpty).join('\n');
}

final class DelayEvent extends CoreEventDto {
  final Delay delay;

  const DelayEvent(this.delay);
}

final class UnknownCoreEvent extends CoreEventDto {
  const UnknownCoreEvent();
}

/// Marks a gap in `events.watch`: events were lost and state derived from them
/// must be read again.
final class EventsResynced extends CoreEventDto {
  const EventsResynced();
}
