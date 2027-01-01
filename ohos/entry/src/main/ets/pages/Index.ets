import { common } from '@kit.AbilityKit';
import { FlutterPage } from '@ohos/flutter_ohos';

const EVENT_BACK_PRESS = 'EVENT_BACK_PRESS';

@Entry(LocalStorage.getShared())
@Component
struct Index {
  @LocalStorageLink('viewId') viewId: string = '';
  private context = getContext(this) as common.UIAbilityContext;

  build() {
    Column() {
      FlutterPage({ viewId: this.viewId })
    }
  }

  onBackPress(): boolean {
    this.context.eventHub.emit(EVENT_BACK_PRESS);
    return true;
  }
}
