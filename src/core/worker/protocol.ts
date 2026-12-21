// Typed RPC messages shared by the worker client and worker entry.

import type { ToolResult, ToolRunInput } from "../types";

export interface RunRequest {
  type: "run";
  id: number;
  implId: string;
  input: ToolRunInput;
  relativePaths?: string[];
  options: Record<string, unknown>;
}

export interface CancelRequest {
  type: "cancel";
  id: number;
}

export interface PingRequest {
  type: "ping";
}

export type WorkerRequest = RunRequest | CancelRequest | PingRequest;

export interface ReadyMessage {
  type: "ready";
}

export interface ProgressMessage {
  type: "progress";
  id: number;
  value: number;
  label?: string;
}

export interface DoneMessage {
  type: "done";
  id: number;
  result: ToolResult;
}

export interface ErrorMessage {
  type: "error";
  id: number;
  message: string;
}

export type WorkerResponse = ReadyMessage | ProgressMessage | DoneMessage | ErrorMessage;
