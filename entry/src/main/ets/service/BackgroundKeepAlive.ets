import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xFF00;
const TAG = 'BackgroundKeepAlive';

/**
 * Continuous background task helper (inspired by ClashBox's BackgroundDownService).
 * Keeps the main UI process alive in background when needed for traffic/log monitoring.
 */
export class BackgroundKeepAlive {
  private running: boolean = false;

  async start(context: common.UIAbilityContext): Promise<boolean> {
    if (this.running) {
      return true;
    }
    const bundleName = context.applicationInfo !== undefined && context.applicationInfo.name.length > 0
      ? context.applicationInfo.name
      : 'io.flclash.ohos';
    const wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: bundleName,
          abilityName: 'EntryAbility',
        },
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
    };

    try {
      const agent: WantAgent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        context,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent,
      );
      this.running = true;
      hilog.info(DOMAIN, TAG, 'Background continuous task started');
      return true;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to start background task: %{public}s', JSON.stringify(err));
      return false;
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.running) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      hilog.info(DOMAIN, TAG, 'Background continuous task stopped');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to stop background task: %{public}s', JSON.stringify(err));
    } finally {
      this.running = false;
    }
  }
}
