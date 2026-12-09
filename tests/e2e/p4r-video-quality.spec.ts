import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { expect, test, type Page } from "@playwright/test";

// Quality check for the eight video tools.
// Input: three seconds of seeded motion, 90 frames at 30 fps, made offline with the ffmpeg CLI.
// Per tool, two runs: quality low (expect 1,500,000 bps) and quality high (expect 12,000,000 bps).
// Assertions: the bitrate spy (wiring), then the high output at least 2x the low output. Medium is not checked.

const VIDEO_TOOLS = ["mute-video", "video-compress", "video-crop", "video-converter", "video-trim", "video-rotate", "video-speed", "video-resize"];

// Records every videoBitsPerSecond passed to MediaRecorder in this document. Re-runs on each navigation.
const RECORDER_SPY = () => {
  const Original = window.MediaRecorder;
  (window as unknown as { __bps: unknown[] }).__bps = [];
  if (!Original) return;
  window.MediaRecorder = class extends Original {
    constructor(stream: MediaStream, options?: MediaRecorderOptions) {
      (window as unknown as { __bps: unknown[] }).__bps.push(options?.videoBitsPerSecond);
      super(stream, options);
    }
  } as typeof MediaRecorder;
};

// Generate a seekable source outside wall-clock capture. A loaded CI worker used to
// drop input frames while Math.random() populated a canvas and MediaRecorder ran.
let cachedClip: Buffer | undefined;
function motionClip(path: string): Buffer {
  if (cachedClip) return cachedClip;
  execFileSync("ffmpeg", [
    "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=640x360:r=30:d=3,noise=alls=60:allf=t+u:all_seed=91",
    "-an", "-c:v", "libvpx", "-b:v", "6M", "-threads", "1", "-deadline", "realtime", "-cpu-used", "5",
    "-fflags", "+bitexact", "-flags:v", "+bitexact", "-map_metadata", "-1", "-f", "webm", path,
  ]);
  cachedClip = readFileSync(path);
  return cachedClip;
}

async function runAt(page: Page, id: string, quality: "low" | "high", clip: Buffer): Promise<{ bps: unknown[]; size: number }> {
  await page.goto("/tools/" + id + "/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
  await page.waitForTimeout(400);
  await page.locator('[data-qa="tool-file-input"]').first().setInputFiles({ name: "motion.webm", mimeType: "video/webm", buffer: clip });
  await page.waitForTimeout(300);
  await page.locator("#option-quality").first().selectOption(quality);
  await page.locator('[data-qa="tool-run"]').first().click();
  const dl = page.locator('[data-qa="tool-output-actions"] :is(button, a)', { hasText: "Download" }).first();
  await expect(dl).toBeVisible({ timeout: 180000 });
  const bps = await page.evaluate(() => (window as unknown as { __bps: unknown[] }).__bps);
  const [d] = await Promise.all([page.waitForEvent("download", { timeout: 60000 }), dl.click()]);
  return { bps, size: readFileSync(await d.path()).length };
}

for (const id of VIDEO_TOOLS) {
  test(id + ": quality reaches the encoder and high output is at least 2x low", async ({ page }, testInfo) => {
    test.setTimeout(480000);
    await page.addInitScript(RECORDER_SPY);
    const clip = motionClip(testInfo.outputPath("quality-motion.webm"));
    const low = await runAt(page, id, "low", clip);
    const high = await runAt(page, id, "high", clip);
    testInfo.annotations.push({ type: "reached", description: `quality-check: low=${low.size}, high=${high.size}` });
    expect(low.bps, "low preset must reach MediaRecorder as 1.5 Mbps").toEqual([1500000]);
    expect(high.bps, "high preset must reach MediaRecorder as 12 Mbps").toEqual([12000000]);
    expect(high.size, "high " + high.size + " bytes must be >= 2 x low " + low.size + " bytes").toBeGreaterThanOrEqual(2 * low.size);
  });
}
