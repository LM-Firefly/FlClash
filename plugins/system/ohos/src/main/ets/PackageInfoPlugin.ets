import { bundleManager } from '@kit.AbilityKit';
import {
  FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler, MethodChannel, MethodResult
} from '@ohos/flutter_ohos';

const CHANNEL = 'dev.fluttercommunity.plus/package_info';

/** Answers `package_info_plus`, which has no HarmonyOS side of its own. */
export class PackageInfoPlugin implements FlutterPlugin, MethodCallHandler {
  getUniqueClassName(): string {
    return 'PackageInfoPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    new MethodChannel(binding.getBinaryMessenger(), CHANNEL).setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    new MethodChannel(binding.getBinaryMessenger(), CHANNEL).setMethodCallHandler(null);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'getAll') {
      result.notImplemented();
      return;
    }
    const bundle = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    result.success(new Map<string, string>([
      ['appName', 'FlClash'],
      ['packageName', bundle.name],
      ['version', bundle.versionName],
      ['buildNumber', bundle.versionCode.toString()],
      ['installTime', bundle.installTime.toString()],
      ['updateTime', bundle.updateTime.toString()]
    ]));
  }
}
