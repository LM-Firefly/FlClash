import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { AbilityPluginBinding, BinaryMessenger, NewWantListener } from '@ohos/flutter_ohos';
import { HeldLinks } from './HeldLinks';
import { PigeonChannel } from './PigeonChannel';

/** The links the ability is opened with, held until Dart takes them. */
export class OpenedLinks implements NewWantListener {
  private readonly takeChannel: PigeonChannel;
  private readonly links: HeldLinks;
  private binding: AbilityPluginBinding | null = null;

  constructor(messenger: BinaryMessenger) {
    this.takeChannel = new PigeonChannel(messenger, 'LinksApi.take');
    const openedChannel = new PigeonChannel(messenger, 'LinksListener.opened');
    this.links = new HeldLinks((link: string, refused: () => void) => openedChannel.tell([link], refused));
    this.takeChannel.answer(async () => this.links.take());
  }

  close(): void {
    this.takeChannel.close();
  }

  attach(binding: AbilityPluginBinding): void {
    this.binding = binding;
    binding.addOnNewWantListener(this);
    const ability: UIAbility = binding.getAbility();
    this.receive(ability.launchWant);
  }

  detach(): void {
    this.binding?.removeOnNewWantListener(this);
    this.binding = null;
  }

  onNewWant(want: Want, launchParams: AbilityConstant.LaunchParam): void {
    this.receive(want);
  }

  private receive(want: Want): void {
    if (want.uri) {
      this.links.deliver(want.uri);
    }
  }
}
