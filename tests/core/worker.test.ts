// @vitest-environment jsdom

import { describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  loadImplementation: vi.fn(),
  usesMainThread: vi.fn(() => true),
}));

vi.mock("../../src/core/runner", () => ({
  loadImplementation: mocks.loadImplementation,
  usesMainThread: mocks.usesMainThread,
}));

import { runInWorker, runOnMainThread, supportsWorkerExecution, terminateWorker } from "../../src/core/worker/client";
import type { ToolImplementation } from "../../src/core/types";

describe("worker client main-thread fallback", () => {
  it("reports no worker support under jsdom", () => {
    expect(supportsWorkerExecution()).toBe(false);
  });

  it("merges options, forwards progress and returns results", async () => {
    const progress: number[] = [];
    const implementation: ToolImplementation = vi.fn(async (input, context) => {
      context.onProgress?.(0.5, "half");
      return { text: `${input.text}:${String((input.options ?? {}).mode)}` };
    });
    mocks.loadImplementation.mockResolvedValue(implementation);
    const result = await runInWorker("sample", { text: "ok" }, { mode: "fast" }, (value) => progress.push(value));
    expect(result.text).toBe("ok:fast");
    expect(progress).toEqual([0.5]);
  });

  it("passes an aborted signal to main-thread implementations", async () => {
    const controller = new AbortController();
    controller.abort();
    let signal: AbortSignal | undefined;
    mocks.loadImplementation.mockResolvedValue(async (_input, context) => {
      signal = context.signal;
      return {};
    });
    await runOnMainThread("sample", { text: "x" }, {}, undefined, controller.signal);
    expect(signal?.aborted).toBe(true);
  });
});

class FakeWorker {
  static instances: FakeWorker[] = [];
  onmessage: ((event: MessageEvent) => void) | null = null;
  onerror: ((event: ErrorEvent) => void) | null = null;
  terminated = false;
  requests: Array<{ type: string; id: number }> = [];

  constructor() {
    FakeWorker.instances.push(this);
  }

  postMessage(message: { type: string; id: number }): void {
    this.requests.push(message);
  }

  terminate(): void {
    this.terminated = true;
  }

  emit(data: unknown): void {
    this.onmessage?.({ data } as MessageEvent);
  }

  runId(): number {
    return this.requests.find((r) => r.type === "run")!.id;
  }
}

describe("worker client timeout", () => {
  function stubWorker(): void {
    FakeWorker.instances = [];
    vi.stubGlobal("Worker", FakeWorker);
    vi.stubGlobal("OffscreenCanvas", class {});
    mocks.usesMainThread.mockReturnValue(false);
  }

  function unstubWorker(): void {
    terminateWorker();
    vi.unstubAllGlobals();
    mocks.usesMainThread.mockReturnValue(true);
  }

  it("times out a wedged run, terminates the worker, and starts fresh on the next run", async () => {
    vi.useFakeTimers();
    try {
      stubWorker();
      const wedged = runInWorker("sample", { text: "x" });
      const wedgedExpectation = expect(wedged).rejects.toThrow(/timed out/);
      await vi.advanceTimersByTimeAsync(30000);
      await wedgedExpectation;
      expect(FakeWorker.instances).toHaveLength(1);
      expect(FakeWorker.instances[0].terminated).toBe(true);

      const fresh = runInWorker("sample", { text: "y" });
      expect(FakeWorker.instances).toHaveLength(2);
      const instance = FakeWorker.instances[1];
      instance.emit({ type: "done", id: instance.runId(), result: { text: "ok" } });
      await expect(fresh).resolves.toEqual({ text: "ok" });
    } finally {
      unstubWorker();
      vi.useRealTimers();
    }
  });

  it("progress messages reset the timeout", async () => {
    vi.useFakeTimers();
    try {
      stubWorker();
      const progress = vi.fn();
      const run = runInWorker("sample", { text: "x" }, undefined, progress);
      const instance = FakeWorker.instances[0];
      const id = instance.runId();
      await vi.advanceTimersByTimeAsync(29000);
      instance.emit({ type: "progress", id, value: 0.5, label: "half" });
      await vi.advanceTimersByTimeAsync(29000);
      instance.emit({ type: "done", id, result: { text: "done" } });
      await expect(run).resolves.toEqual({ text: "done" });
      expect(progress).toHaveBeenCalledWith(0.5, "half");
    } finally {
      unstubWorker();
      vi.useRealTimers();
    }
  });
});
