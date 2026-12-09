import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

extension CustomProxyFieldPresentation on ProxyField {
  String label(AppLocalizations l) => switch (this) {
    ProxyField.username => l.username,
    ProxyField.password => l.password,
    ProxyField.uuid => 'UUID',
    ProxyField.psk || ProxyField.preSharedKey => l.preSharedKey,
    ProxyField.authStr => l.password,
    ProxyField.key => l.secretKey,
    ProxyField.privateKey => l.privateKey,
    ProxyField.publicKey => l.publicKey,
    ProxyField.privateKeyPassphrase => l.privateKeyPassphrase,
    ProxyField.cipher => l.cipher,
    ProxyField.alterId => 'Alter ID',
    ProxyField.protocol => l.protocol,
    ProxyField.obfs => l.obfs,
    ProxyField.transport => l.transport,
    ProxyField.network => l.network,
    ProxyField.up => l.uploadBandwidth,
    ProxyField.down => l.downloadBandwidth,
    ProxyField.flow => 'Flow',
    ProxyField.wsPath => 'WebSocket Path',
    ProxyField.wsHost => 'WebSocket Host',
    ProxyField.wsHeaders => l.transportHeaders('WebSocket'),
    ProxyField.wsMaxEarlyData => 'Max Early Data',
    ProxyField.wsEarlyDataHeaderName => 'Early Data Header',
    ProxyField.wsHttpUpgrade => 'HTTPUpgrade',
    ProxyField.wsHttpUpgradeFastOpen => 'HTTPUpgrade Fast Open',
    ProxyField.httpMethod => 'HTTP Method',
    ProxyField.httpPath => 'HTTP Path',
    ProxyField.httpHost => 'HTTP Host',
    ProxyField.httpHeaders => l.transportHeaders('HTTP'),
    ProxyField.h2Host => 'HTTP/2 Host',
    ProxyField.h2Path => 'HTTP/2 Path',
    ProxyField.grpcServiceName => 'gRPC Service Name',
    ProxyField.xhttpPath => 'XHTTP Path',
    ProxyField.xhttpHost => 'XHTTP Host',
    ProxyField.mkcpSeed => 'mKCP Seed',
    ProxyField.mkcpHeader => 'mKCP Header',
    ProxyField.mekyaUrl => 'Mekya URL',
    ProxyField.headers => l.requestHeaders,
    ProxyField.tls => 'TLS',
    ProxyField.sni || ProxyField.servername => 'SNI',
    ProxyField.alpn => 'ALPN',
    ProxyField.skipCertVerify => l.skipCertVerify,
    ProxyField.clientFingerprint => l.clientFingerprint,
    ProxyField.realityPublicKey => 'Reality Public Key',
    ProxyField.realityShortId => 'Reality Short ID',
    ProxyField.plugin => l.plugin,
    ProxyField.pluginMode => l.pluginMode,
    ProxyField.pluginHost => l.pluginHost,
    ProxyField.pluginPath => l.pluginPath,
    ProxyField.pluginUsername => l.pluginUsername,
    ProxyField.pluginPassword => l.pluginPassword,
    ProxyField.pluginVersion => l.protocolVersion,
    ProxyField.pluginVersionHint => 'TLS Version',
    ProxyField.pluginRestlsScript => 'Restls Script',
    ProxyField.pluginKey => l.secretKey,
    ProxyField.pluginCrypt => l.pluginCipher,
    ProxyField.pluginTls => 'TLS',
    ProxyField.pluginMux => 'Mux',
    ProxyField.pluginSkipCertVerify => l.skipCertVerify,
    ProxyField.udpOverTcp => 'UDP over TCP',
    ProxyField.protocolParam => l.protocolParam,
    ProxyField.obfsParam => l.obfsParam,
    ProxyField.obfsPassword || ProxyField.obfsSecret => l.obfsPassword,
    ProxyField.obfsMode => l.obfsMode,
    ProxyField.obfsHost => l.obfsHost,
    ProxyField.version => l.protocolVersion,
    ProxyField.ports => l.portHopping,
    ProxyField.hopInterval => l.hopInterval,
    ProxyField.congestionController => l.congestionControl,
    ProxyField.udpRelayMode => l.udpRelayMode,
    ProxyField.reduceRtt => '0-RTT',
    ProxyField.ip => 'IPv4',
    ProxyField.ipv6 => 'IPv6',
    ProxyField.allowedIps => l.allowedIps,
    ProxyField.dns => 'DNS',
    ProxyField.remoteDnsResolve => l.remoteDnsResolve,
    ProxyField.mtu => 'MTU',
    ProxyField.tfo => 'TCP Fast Open',
    ProxyField.mptcp => 'MPTCP',
    ProxyField.interfaceName => l.interfaceName,
    ProxyField.routingMark => l.routingMark,
    ProxyField.ipVersion => l.ipVersion,
  };

  bool get isCredential => switch (this) {
    ProxyField.username ||
    ProxyField.password ||
    ProxyField.uuid ||
    ProxyField.psk ||
    ProxyField.key ||
    ProxyField.privateKey ||
    ProxyField.publicKey ||
    ProxyField.privateKeyPassphrase ||
    ProxyField.preSharedKey ||
    ProxyField.authStr => true,
    _ => false,
  };

  ProxyOptionSection get section => switch (this) {
    _ when isCredential => ProxyOptionSection.authentication,
    ProxyField.network ||
    ProxyField.flow ||
    ProxyField.wsPath ||
    ProxyField.wsHost ||
    ProxyField.wsHeaders ||
    ProxyField.wsMaxEarlyData ||
    ProxyField.wsEarlyDataHeaderName ||
    ProxyField.wsHttpUpgrade ||
    ProxyField.wsHttpUpgradeFastOpen ||
    ProxyField.httpMethod ||
    ProxyField.httpPath ||
    ProxyField.httpHost ||
    ProxyField.httpHeaders ||
    ProxyField.h2Host ||
    ProxyField.h2Path ||
    ProxyField.grpcServiceName ||
    ProxyField.xhttpPath ||
    ProxyField.xhttpHost ||
    ProxyField.mkcpSeed ||
    ProxyField.mkcpHeader ||
    ProxyField.mekyaUrl => ProxyOptionSection.transport,
    ProxyField.tls ||
    ProxyField.sni ||
    ProxyField.servername ||
    ProxyField.alpn ||
    ProxyField.skipCertVerify ||
    ProxyField.clientFingerprint ||
    ProxyField.realityPublicKey ||
    ProxyField.realityShortId => ProxyOptionSection.tls,
    ProxyField.tfo ||
    ProxyField.mptcp ||
    ProxyField.interfaceName ||
    ProxyField.routingMark ||
    ProxyField.ipVersion => ProxyOptionSection.connection,
    _ => ProxyOptionSection.other,
  };

  int get maxLength => switch (this) {
    ProxyField.username => TextInputLimits.userName,
    ProxyField.interfaceName || ProxyField.alpn => TextInputLimits.name,
    ProxyField.ip ||
    ProxyField.ipv6 ||
    ProxyField.allowedIps => TextInputLimits.cidr,
    ProxyField.dns => TextInputLimits.dnsServer,
    ProxyField.wsPath ||
    ProxyField.httpPath ||
    ProxyField.h2Path ||
    ProxyField.xhttpPath ||
    ProxyField.mekyaUrl ||
    ProxyField.pluginPath => TextInputLimits.url,
    _ when kind == ProxyFieldKind.number => TextInputLimits.number,
    _ => TextInputLimits.domain,
  };

  String? get hintText => switch (this) {
    ProxyField.up || ProxyField.down => '100 Mbps',
    ProxyField.ports => '443,8000-9000',
    ProxyField.httpMethod => 'GET',
    _ => null,
  };
}

enum ProxyOptionSection {
  authentication,
  transport,
  tls,
  other,
  connection;

  String label(AppLocalizations l) => switch (this) {
    authentication => l.authentication,
    transport => l.transport,
    tls => 'TLS',
    other => l.other,
    connection => l.connection,
  };
}

class ProxyTextFieldRow extends StatelessWidget {
  final String title;
  final String fieldKey;
  final int revision;
  final String? value;
  final int maxLength;
  final String? hintText;
  final bool digitsOnly;
  final bool policyName;
  final bool invalid;
  final bool obscureText;
  final Widget? leading;
  final Widget? suffix;
  final ValueChanged<Object?> onChanged;

  const ProxyTextFieldRow({
    super.key,
    required this.title,
    required this.fieldKey,
    required this.revision,
    required this.value,
    required this.maxLength,
    required this.onChanged,
    this.hintText,
    this.digitsOnly = false,
    this.policyName = false,
    this.invalid = false,
    this.obscureText = false,
    this.leading,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    final field = FormRowTextField(
      key: ValueKey('$fieldKey-$revision'),
      initialValue: value,
      obscureText: obscureText,
      keyboardType: digitsOnly ? TextInputType.number : TextInputType.text,
      inputFormatters: digitsOnly
          ? TextInputLimits.digitsOnly(maxLength)
          : policyName
          ? TextInputLimits.policyName(maxLength)
          : TextInputLimits.limit(maxLength),
      onChanged: (value) {
        onChanged(digitsOnly ? int.tryParse(value) : value);
      },
      hintText: hintText ?? context.appLocalizations.optional,
    );
    final suffix = this.suffix;
    return FormRow(
      title: title,
      invalid: invalid,
      leading: leading,
      trailing: suffix == null
          ? field
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: field),
                suffix,
              ],
            ),
    );
  }
}

class ProxySecretFieldRow extends StatelessWidget {
  final String title;
  final String fieldKey;
  final int revision;
  final String? value;
  final String? hintText;
  final bool revealed;
  final VoidCallback onToggleReveal;
  final Widget? leading;
  final ValueChanged<Object?> onChanged;

  const ProxySecretFieldRow({
    super.key,
    required this.title,
    required this.fieldKey,
    required this.revision,
    required this.value,
    required this.revealed,
    required this.onToggleReveal,
    required this.onChanged,
    this.hintText,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ProxyTextFieldRow(
      title: title,
      fieldKey: fieldKey,
      revision: revision,
      value: value,
      maxLength: TextInputLimits.password,
      hintText: hintText,
      obscureText: !revealed,
      leading: leading,
      onChanged: onChanged,
      suffix: MinIconButtonTheme(
        child: IconButton(
          tooltip: revealed
              ? appLocalizations.hidePassword
              : appLocalizations.showPassword,
          onPressed: onToggleReveal,
          icon: GlyphIcon(revealed ? AppGlyphs.eyeOff : AppGlyphs.eye),
        ),
      ),
    );
  }
}

class ProxySwitchFieldRow extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? leading;

  const ProxySwitchFieldRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return FormRow(
      title: title,
      leading: leading,
      onPressed: () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }
}

class ProxyPickerFieldRow extends StatelessWidget {
  final String title;
  final String value;
  final VoidCallback onPressed;
  final Widget? leading;

  const ProxyPickerFieldRow({
    super.key,
    required this.title,
    required this.value,
    required this.onPressed,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return FormRow(
      title: title,
      leading: leading,
      onPressed: onPressed,
      trailing: Row(
        spacing: 4,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              value,
              style: context.listTitleStyle.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
    );
  }
}
