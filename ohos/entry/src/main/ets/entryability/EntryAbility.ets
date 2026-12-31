import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { TunnelPlugin } from '../tunnel/TunnelPlugin';

export default class EntryAbility extends FlutterAbility {
  private tunnel: TunnelPlugin | null = null;

  configureFlutterEngine(flutterEngine: FlutterEngine): void {
    super.configureFlutterEngine(flutterEngine);
    GeneratedPluginRegistrant.registerWith(flutterEngine);
    this.tunnel = new TunnelPlugin(this.context);
    flutterEngine.getPlugins()?.add(this.tunnel);
  }

  onForeground(): void {
    super.onForeground();
    this.tunnel?.onForeground();
  }
}
