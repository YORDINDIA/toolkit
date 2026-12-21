// Module worker entry. Browsers expose OffscreenCanvas here; implementations
// that use it run without touching the main thread.

import { IMPL_LOADERS } from "../impl-manifest.generated";
import type { ToolImplementation } from "../types";
import type { CancelRequest, RunRequest, WorkerRequest, WorkerResponse } from "./protocol";

interface WorkerScope {
  postMessage(message: WorkerResponse): void;
  onmessage: ((event: MessageEvent<WorkerRequest>) => void) | null;
}

const scope = self as unknown as WorkerScope;
const loaders = IMPL_LOADERS as Record<string, () => Promise<{ default: ToolImplementation }>>;
const implementations = new Map<string, ToolImplementation>();
const controllers = new Map<number, AbortController>();
const cancelled = new Set<number>();

function post(message: WorkerResponse): void {
  scope.postMessage(message);
}

async function execute(request: RunRequest): Promise<void> {
  const { id, implId } = request;
  let implementation = implementations.get(implId);
  try {
    if (!implementation) {
      const loader = loaders[implId];
      if (!loader) throw new Error(`No implementation registered for "${implId}".`);
      const module = await loader();
      if (typeof module.default !== "function") {
        throw new Error(`Implementation "${implId}" has no default function.`);
      }
      implementation = module.default;
      implementations.set(implId, implementation);
    }
    if (cancelled.has(id)) throw new Error("run cancelled");

    // Structured cloning a File discards custom folder paths from Android.
    request.input.files?.forEach((file, index) => {
      const path = request.relativePaths?.[index];
      if (path && !file.webkitRelativePath) Object.defineProperty(file, "webkitRelativePath", { value: path });
    });
    const controller = new AbortController();
    controllers.set(id, controller);
    const result = await implementation(
      { ...request.input, options: request.options },
      {
        signal: controller.signal,
        onProgress: (value: number, label?: string) => {
          if (!cancelled.has(id)) post({ type: "progress", id, value, label });
        },
      },
    );
    if (cancelled.has(id)) throw new Error("run cancelled");
    post({ type: "done", id, result });
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    post({ type: "error", id, message });
  } finally {
    controllers.delete(id);
    cancelled.delete(id);
  }
}

function cancel(request: CancelRequest): void {
  cancelled.add(request.id);
  controllers.get(request.id)?.abort();
}

scope.onmessage = (event: MessageEvent<WorkerRequest>) => {
  const request = event.data;
  if (request.type === "run") void execute(request);
  else if (request.type === "cancel") cancel(request);
  else if (request.type === "ping") post({ type: "ready" });
};

post({ type: "ready" });
