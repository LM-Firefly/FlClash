import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * Asks the system not to suspend the app while the VPN is up: the extension ends with the app's
 * process. The tunnel does not depend on the answer.
 */
export class KeepRunning {
  private readonly context: common.UIAbilityContext;
  private wanted: boolean = false;
  private refused: boolean = false;
  private last: Promise<void> = Promise.resolve();

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  set(wanted: boolean): void {
    if (wanted === this.wanted) {
      return;
    }
    this.wanted = wanted;
    this.ask();
  }

  /** The system refuses an app that has left the foreground, so one that is back asks again. */
  retry(): void {
    if (this.wanted && this.refused) {
      this.ask();
    }
  }

  private ask(): void {
    const wanted = this.wanted;
    this.last = this.last.then(() => wanted ? this.start() : this.stop()).then(() => {
      this.refused = false;
    }, (error: BusinessError) => {
      this.refused = true;
      hilog.warn(0, 'FlClash', 'The background task: %{public}s', error.message);
    });
  }

  private async start(): Promise<void> {
    const agent = await wantAgent.getWantAgent({
      wants: [{ bundleName: this.context.abilityInfo.bundleName, abilityName: this.context.abilityInfo.name }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0
    });
    await backgroundTaskManager.startBackgroundRunning(this.context,
      backgroundTaskManager.BackgroundMode.DATA_TRANSFER, agent);
  }

  private stop(): Promise<void> {
    return backgroundTaskManager.stopBackgroundRunning(this.context);
  }
}
