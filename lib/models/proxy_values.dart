/// The values the node form and the editor's completion both offer, in order.
library;

const customProxyTypes = [
  'ss',
  'ssr',
  'socks5',
  'http',
  'vmess',
  'vless',
  'snell',
  'trojan',
  'hysteria',
  'hysteria2',
  'wireguard',
  'tuic',
  'shadowquic',
  'gost-relay',
  'direct',
  'dns',
  'reject',
  'rematch',
  'ssh',
  'mieru',
  'anytls',
  'naive',
  'masque',
  'trusttunnel',
  'openvpn',
  'easytier',
];

const _ssAeadCiphers = [
  'aes-128-gcm',
  'aes-256-gcm',
  'chacha20-ietf-poly1305',
  'xchacha20-ietf-poly1305',
  '2022-blake3-aes-128-gcm',
  '2022-blake3-aes-256-gcm',
  '2022-blake3-chacha20-poly1305',
];

const _streamCiphers = [
  'aes-128-ctr',
  'aes-192-ctr',
  'aes-256-ctr',
  'aes-128-cfb',
  'aes-192-cfb',
  'aes-256-cfb',
  'rc4-md5',
  'chacha20-ietf',
];

const ssCiphers = [..._ssAeadCiphers, ...ssrCiphers];

/// The core's own server has neither chacha20 nor xchacha20.
const ssListenerCiphers = [..._ssAeadCiphers, ..._streamCiphers, 'none'];

/// ShadowsocksR takes stream ciphers only.
const ssrCiphers = [..._streamCiphers, 'xchacha20', 'chacha20', 'none'];

const trojanSsMethods = [
  'aes-128-gcm',
  'aes-256-gcm',
  'chacha20-ietf-poly1305',
  'xchacha20-ietf-poly1305',
];

const vmessCiphers = [
  'auto',
  'aes-128-gcm',
  'chacha20-poly1305',
  'aes-128-cfb',
  'none',
  'zero',
];

const openVpnCiphers = [
  'AES-128-GCM',
  'AES-192-GCM',
  'AES-256-GCM',
  'AES-128-CBC',
  'AES-192-CBC',
  'AES-256-CBC',
  'CHACHA20-POLY1305',
];

const openVpnAuths = ['SHA256', 'SHA1', 'SHA384', 'SHA512', 'MD5'];

const openVpnProtos = ['udp', 'tcp'];

const openVpnKeyDirections = ['0', '1'];

const openVpnCompLzo = ['no', 'yes', 'adaptive'];

const ssrProtocols = [
  'origin',
  'auth_sha1_v4',
  'auth_aes128_md5',
  'auth_aes128_sha1',
  'auth_chain_a',
  'auth_chain_b',
];

const ssrObfs = [
  'plain',
  'http_simple',
  'http_post',
  'random_head',
  'tls1.2_ticket_auth',
  'tls1.2_ticket_fastauth',
];

const hysteriaProtocols = ['udp', 'wechat-video'];

const hysteria2Obfs = ['salamander', 'gecko'];

const ssPlugins = ['obfs', 'v2ray-plugin', 'gost-plugin', 'shadow-tls', 'jls'];

const snellObfsModes = ['http', 'tls', 'shadow-tls', 'jls'];

const snellModes = ['default', 'unshaped', 'unsafe-raw'];

const vmessNetworks = ['tcp', 'ws', 'http', 'h2', 'grpc'];

const vlessNetworks = [...vmessNetworks, 'xhttp'];

const trojanNetworks = ['tcp', 'ws', 'grpc'];

const connectIpProtocol = 'connect-ip';

/// Cloudflare's mode is the one a node without `protocol` is in.
const masqueModes = ['', connectIpProtocol];

const masqueNetworks = ['h3', 'h2', 'h3-l4proxy'];

const connectIpNetworks = ['h3', 'h2', 'h1'];

const xhttpModes = ['auto', 'stream-one', 'stream-up', 'packet-up'];

const vlessFlows = ['xtls-rprx-vision'];

const packetEncodings = ['xudp', 'packetaddr'];

const clientFingerprints = [
  'chrome',
  'firefox',
  'safari',
  'ios',
  'android',
  'edge',
  '360',
  'qq',
  'random',
  'chrome120',
  'firefox120',
  'safari16',
  'none',
];

const smuxProtocols = ['h2mux', 'smux', 'yamux'];

const quicCongestionControls = [
  'cubic',
  'new_reno',
  'bbr',
  'bbr_meta_v1',
  'bbr_meta_v2',
];

const naiveCongestionControls = ['cubic', 'bbr', 'reno'];

const bbrProfiles = ['standard', 'conservative', 'aggressive'];

const udpRelayModes = ['native', 'quic'];

const mieruTransports = ['TCP', 'UDP'];

const mieruMultiplexing = [
  'MULTIPLEXING_DEFAULT',
  'MULTIPLEXING_OFF',
  'MULTIPLEXING_LOW',
  'MULTIPLEXING_MIDDLE',
  'MULTIPLEXING_HIGH',
];

const mieruHandshakeModes = [
  'HANDSHAKE_DEFAULT',
  'HANDSHAKE_STANDARD',
  'HANDSHAKE_NO_WAIT',
];
