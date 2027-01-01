import { AbilityAware, AbilityPluginBinding, FlutterPlugin, FlutterPluginBinding } from '@ohos/flutter_ohos';
import { Certificates } from './Certificates';
import { Device } from './Device';
import { OpenedLinks } from './OpenedLinks';
import { PackageInfoPlugin } from './PackageInfoPlugin';

export class SystemPlugin implements FlutterPlugin, AbilityAware {
  private readonly packageInfo: PackageInfoPlugin = new PackageInfoPlugin();
  private links: OpenedLinks | null = null;
  private certificates: Certificates | null = null;
  private device: Device | null = null;

  getUniqueClassName(): string {
    return 'SystemPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.packageInfo.onAttachedToEngine(binding);
    this.links = new OpenedLinks(binding.getBinaryMessenger());
    this.certificates = new Certificates(binding.getBinaryMessenger());
    this.device = new Device(binding.getBinaryMessenger());
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.packageInfo.onDetachedFromEngine(binding);
    this.links?.close();
    this.links = null;
    this.certificates?.close();
    this.certificates = null;
    this.device?.close();
    this.device = null;
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    this.links?.attach(binding);
    this.certificates?.attach(binding.getAbility().context);
    this.device?.attach(binding.getAbility().context);
  }

  onDetachedFromAbility(): void {
    this.links?.detach();
    this.certificates?.attach(null);
    this.device?.attach(null);
  }
}
