import { common } from '@kit.AbilityKit';
import { BinaryMessenger } from '@ohos/flutter_ohos';
import { PigeonChannel } from './PigeonChannel';

export class Device {
  private readonly backChannel: PigeonChannel;
  private context: common.UIAbilityContext | null = null;

  constructor(messenger: BinaryMessenger) {
    this.backChannel = new PigeonChannel(messenger, 'OhosDeviceApi.moveToBack');
    this.backChannel.answer(() => this.moveToBack());
  }

  attach(context: common.UIAbilityContext | null): void {
    this.context = context;
  }

  close(): void {
    this.backChannel.close();
  }

  private async moveToBack(): Promise<Object | null> {
    if (this.context === null) {
      throw new Error('no ability to move to the background');
    }
    await this.context.moveAbilityToBackground();
    return null;
  }
}
