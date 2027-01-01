export interface UserCertificate {
  state: boolean;
  fingerprintSha256: string;
}

export type CertificateState = 'absent' | 'disabled' | 'trusted';

// `CM_ERROR_NO_FOUND`: the user deleted it since the list was read.
const NO_FOUND = 17500002;

const digits = (fingerprint: string): string => fingerprint.replace(/[^0-9a-f]/gi, '').toUpperCase();

/** How the user's trusted certificates hold the one with this SHA-256, of which there may be several copies. */
export async function stateOfCertificate(
  fingerprint: string, uris: string[], read: (uri: string) => Promise<UserCertificate | undefined>
): Promise<CertificateState> {
  let state: CertificateState = 'absent';
  for (const uri of uris) {
    const found = await read(uri).catch((error: { code?: number }) => {
      if (error.code !== NO_FOUND) {
        throw error;
      }
      return undefined;
    });
    if (found === undefined || digits(found.fingerprintSha256) !== digits(fingerprint)) {
      continue;
    }
    if (found.state) {
      return 'trusted';
    }
    state = 'disabled';
  }
  return state;
}
