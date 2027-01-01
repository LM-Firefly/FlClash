import { BusinessError } from '@kit.BasicServicesKit';
import { BasicMessageChannel, BinaryMessenger, Reply, StandardMessageCodec } from '@ohos/flutter_ohos';

/** One method as Pigeon puts it on a channel. It writes no ArkTS, so this side is kept by hand. */
export class PigeonChannel {
  private readonly channel: BasicMessageChannel<ESObject>;

  constructor(messenger: BinaryMessenger, method: string) {
    this.channel = new BasicMessageChannel<ESObject>(
      messenger, `dev.flutter.pigeon.system.${method}`, StandardMessageCodec.INSTANCE);
  }

  answer(work: (args: Array<Object>) => Promise<Object | null>): void {
    this.channel.setMessageHandler({
      onMessage(message: ESObject, reply: Reply<ESObject>): void {
        work(message as Array<Object>)
          .then((value: Object | null) => reply.reply([value]))
          .catch((error: BusinessError) => reply.reply([`${error.code ?? error.name}`, error.message, null]));
      }
    });
  }

  close(): void {
    this.channel.setMessageHandler(null);
  }

  /** Dart answers an empty list. No answer at all means nobody listens there. */
  tell(args: Array<Object>, refused: () => void): void {
    this.channel.send(args, (answer: ESObject) => {
      if (answer === null || answer === undefined || (answer as Array<Object>).length > 1) {
        refused();
      }
    });
  }
}
