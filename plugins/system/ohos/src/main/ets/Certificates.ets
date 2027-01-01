import { common } from '@kit.AbilityKit';
import { certificateManager, certificateManagerDialog } from '@kit.DeviceCertificateKit';
import { BinaryMessenger } from '@ohos/flutter_ohos';
import { PigeonChannel } from './PigeonChannel';
import { stateOfCertificate } from './UserCertificates';

/** The system's half of `OhosMitmTrustStore` in `lib/common/mitm_trust_guided.dart`. */
export class Certificates {
  private readonly channels: PigeonChannel[];
  private context: common.UIAbilityContext | null = null;

  constructor(messenger: BinaryMessenger) {
    const state = new PigeonChannel(messenger, 'OhosCertificatesApi.stateOf');
    const install = new PigeonChannel(messenger, 'OhosCertificatesApi.openInstallPage');
    const trusted = new PigeonChannel(messenger, 'OhosCertificatesApi.openTrustedPage');
    this.channels = [state, install, trusted];
    state.answer((args: Array<Object>) => this.stateOf(args[0] as string));
    install.answer(() => this.open(certificateManagerDialog.CertificateDialogPageType.PAGE_INSTALL_CERTIFICATE));
    trusted.answer(() => this.open(certificateManagerDialog.CertificateDialogPageType.PAGE_CA_CERTIFICATE));
  }

  attach(context: common.UIAbilityContext | null): void {
    this.context = context;
  }

  close(): void {
    this.channels.forEach((channel: PigeonChannel) => channel.close());
  }

  private async stateOf(fingerprint: string): Promise<Object | null> {
    const all = await certificateManager.getAllUserTrustedCertificates();
    const uris = (all.certList ?? []).map((certificate: certificateManager.CertAbstract) => certificate.uri);
    return stateOfCertificate(fingerprint, uris,
      async (uri: string) => (await certificateManager.getUserTrustedCertificate(uri)).certInfo);
  }

  private async open(page: certificateManagerDialog.CertificateDialogPageType): Promise<Object | null> {
    if (this.context === null) {
      throw new Error('no ability to open the page from');
    }
    await certificateManagerDialog.openCertificateManagerDialog(this.context, page);
    return null;
  }
}
