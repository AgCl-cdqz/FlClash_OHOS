import { hilog } from '@kit.PerformanceAnalysisKit';
import concord from 'libconcord_napi.so';
import { RpcEnvelope, WatchEventParams } from './ConcordTypes';

const DOMAIN = 0xFF00;
const TAG = 'ConcordRpc';

interface PendingCall {
  resolve: (resultJson: string) => void;
  reject: (err: Error) => void;
  timerId: number;
}

export class ConcordRpcClient {
  private localSessionId: string = '0';
  private ipcConnId: number = 0;
  private connectSeq: number = 0;
  private nextId: number = 1;
  private pending: Map<number, PendingCall> = new Map();
  private watchHandlers: Map<number, (evJson: string) => void> = new Map();
  private onDisconnectCb: (() => void) | undefined = undefined;

  isConnected(): boolean {
    return this.localSessionId !== '0' || this.ipcConnId > 0;
  }

  attachLocal(): boolean {
    this.close();
    const sid = concord.openSession((frame: string) => {
      this.handleFrame(frame);
    });
    if (sid === '0') {
      return false;
    }
    this.localSessionId = sid;
    return true;
  }

  connectIpc(socketPath: string, tokenHex32: string, onDisconnect?: () => void): Promise<boolean> {
    this.close();
    const seq = ++this.connectSeq;
    this.onDisconnectCb = onDisconnect;
    return concord.connectIpc(
      socketPath,
      tokenHex32,
      (frame: string) => {
        if (seq !== this.connectSeq) {
          return;
        }
        this.handleFrame(frame);
      },
      () => {
        if (seq !== this.connectSeq) {
          return;
        }
        hilog.info(DOMAIN, TAG, 'IPC disconnected');
        this.ipcConnId = 0;
        this.rejectAllPending('IPC disconnected');
        this.watchHandlers.clear();
        if (this.onDisconnectCb !== undefined) {
          this.onDisconnectCb();
        }
      },
    ).then((cid: number): boolean => {
      if (cid <= 0) {
        return false;
      }
      if (seq !== this.connectSeq) {
        concord.closeIpc(cid);
        return false;
      }
      this.ipcConnId = cid;
      return true;
    });
  }

  close(): void {
    this.connectSeq++;
    if (this.localSessionId !== '0') {
      concord.closeSession(this.localSessionId);
      this.localSessionId = '0';
    }
    if (this.ipcConnId > 0) {
      concord.closeIpc(this.ipcConnId);
      this.ipcConnId = 0;
    }
    this.rejectAllPending('RPC client closed');
    this.watchHandlers.clear();
  }

  private rejectAllPending(reason: string): void {
    this.pending.forEach((entry: PendingCall) => {
      clearTimeout(entry.timerId);
      entry.reject(new Error(reason));
    });
    this.pending.clear();
  }

  private sendRaw(payload: string): boolean {
    if (this.localSessionId !== '0') {
      return concord.sendFrame(this.localSessionId, payload);
    }
    if (this.ipcConnId > 0) {
      return concord.sendIpcFrame(this.ipcConnId, payload);
    }
    return false;
  }

  callRaw(method: string, paramsJson: string = '{}', timeoutMs: number = 15000): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      if (!this.isConnected()) {
        reject(new Error(`Not connected when calling ${method}`));
        return;
      }
      const id = this.nextId++;
      const frame = `{"jsonrpc":"2.0","id":${id},"method":${JSON.stringify(method)},"params":${paramsJson}}`;
      const timerId = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`RPC timeout (${timeoutMs}ms): ${method}`));
      }, timeoutMs);

      this.pending.set(id, { resolve, reject, timerId });
      if (!this.sendRaw(frame)) {
        clearTimeout(timerId);
        this.pending.delete(id);
        reject(new Error(`Failed to send RPC frame: ${method}`));
      }
    });
  }

  async watch(method: string, paramsJson: string, onEvent: (eventJson: string) => void): Promise<number> {
    const resStr = await this.callRaw(method, paramsJson);
    const parsed = JSON.parse(resStr) as Record<string, Object>;
    const subId = parsed['sub'] !== undefined ? Number(parsed['sub']) : -1;
    if (subId >= 0) {
      this.watchHandlers.set(subId, onEvent);
      // Grant initial batch credit per concord_rpc protocol (`$/credit` takes `sub` and `n`).
      this.sendCredit(subId, 4);
    }
    if (parsed['snapshot'] !== undefined) {
      onEvent(JSON.stringify(parsed['snapshot']));
    }
    return subId;
  }

  private sendCredit(sub: number, count: number): void {
    const frame = `{"jsonrpc":"2.0","method":"$/credit","params":{"sub":${sub},"n":${count}}}`;
    this.sendRaw(frame);
  }

  private handleFrame(frame: string): void {
    try {
      const msg = JSON.parse(frame) as RpcEnvelope;
      if (msg.id !== undefined && this.pending.has(msg.id)) {
        const entry = this.pending.get(msg.id)!;
        this.pending.delete(msg.id);
        clearTimeout(entry.timerId);
        if (msg.error !== undefined) {
          const errMsg = msg.error.message ?? JSON.stringify(msg.error);
          entry.reject(new Error(`RPC error (${msg.error.code ?? -1}): ${errMsg}`));
        } else {
          entry.resolve(msg.result !== undefined ? JSON.stringify(msg.result) : '{}');
        }
        return;
      }

      if (msg.method === '$/event' && msg.params !== undefined) {
        const evParams = msg.params as WatchEventParams;
        const subId = evParams.sub !== undefined ? evParams.sub : -1;
        const handler = this.watchHandlers.get(subId);
        if (handler !== undefined && evParams.data !== undefined) {
          for (let i = 0; i < evParams.data.length; i++) {
            handler(JSON.stringify(evParams.data[i]));
          }
          this.sendCredit(subId, 1);
        }
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'handleFrame parse failed: %{public}s', JSON.stringify(err));
    }
  }
}
