export const startCore: () => number;
export const setPlatformHostProcessProtected: () => number;
export const clearPlatformHost: () => number;
export const adoptFd: (fd: number) => string;
export const listen: (socketPath: string, tokenHex32: string) => number;
export const listenStop: () => void;
export const openSession: (onFrame: (jsonMessage: string) => void) => string;
export const sendFrame: (sessionId: string, jsonMessage: string) => boolean;
export const closeSession: (sessionId: string) => void;
export const connectIpc: (
  socketPath: string,
  tokenHex32: string,
  onFrame: (jsonMessage: string) => void,
  onClose: () => void
) => Promise<number>;
export const sendIpcFrame: (connId: number, jsonMessage: string) => boolean;
export const closeIpc: (connId: number) => void;
