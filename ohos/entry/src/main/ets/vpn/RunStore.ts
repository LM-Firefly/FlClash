/** What the app reads of `run.json`, which `services/tunnel` writes under `<shared>/tunnel`. */
export interface TunnelRecord {
  run: { epoch: number } | null;
  ends: { epoch: number }[];
  failure: { request: string | null } | null;
}

export interface TunnelNetwork {
  addresses: string[];
  dns: string[];
  routes: string[];
  mtu: number;
}
