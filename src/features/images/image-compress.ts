import type { ToolImplementation, ToolResult } from "../../core/types";
import { buildZip } from "./helpers/batch";
import { canvasSize, getCapabilities, parseFormat, parseNumber, report, type CanvasLike } from "./helpers/canvas";
import { resizeCanvas } from "./helpers/geometry";
import { baseName, encodeCanvas, getFiles, loadImages } from "./helpers/tool-kit";

// Image Compressor, Image Optimizer and Batch Compressor share this module.
// Every file is decoded and honestly re-encoded at the requested quality.
// Scales the canvas down so its longest side is at most `limit` pixels. Smaller images are not enlarged.
function capLongestSide(canvas: CanvasLike, limit: unknown, signal?: AbortSignal): CanvasLike {
  const max = Number(limit);
  if (!Number.isFinite(max) || max <= 0) return canvas;
  const { width, height } = canvasSize(canvas);
  const scale = Math.min(1, max / Math.max(width, height));
  if (scale >= 1) return canvas;
  return resizeCanvas(canvas, Math.max(1, Math.round(width * scale)), Math.max(1, Math.round(height * scale)), "stretch", "#ffffff", signal);
}

function sourceFormatOf(file: File): string {
  const supported = ["png", "jpeg", "webp", "avif"];
  const fromType = parseFormat(file.type, "jpeg");
  if (supported.includes(fromType)) return fromType;
  const fromExt = parseFormat(file.name.split(".").pop(), "jpeg");
  return supported.includes(fromExt) ? fromExt : "jpeg";
}

const impl: ToolImplementation = async (input, ctx): Promise<ToolResult> => {
  const options = input.options ?? {};
  const batch = options.batch === true;
  const files = getFiles(input, 1, batch ? 500 : 1);
  const images = await loadImages(files, ctx.signal, ctx);
  let format = parseFormat(options.format ?? options.to, "jpeg");
  const rawQuality = Number(options.quality);
  const normalizedQuality = Number.isFinite(rawQuality) && rawQuality > 1 ? rawQuality / 100 : options.quality;
  const quality = parseNumber(normalizedQuality, options.optimize ? 0.82 : 0.86, 0.01, 1);
  let notice: string | undefined;
  const caps = await getCapabilities();
  if (caps.encode[format] === false) {
    if (options.allowFallback !== false) {
      format = "jpeg";
      notice = `${String(options.format ?? format).toUpperCase()} export is not supported in this browser; JPEG was used instead.`;
    } else {
      throw new Error(`This browser cannot encode ${format.toUpperCase()}. Choose PNG or JPEG.`);
    }
  }
  const encoded: Array<{ name: string; blob: Blob }> = [];
  let keptOriginal = false;
  for (let index = 0; index < images.length; index++) {
    const image = images[index];
    const item = await encodeCanvas(capLongestSide(image.canvas, options.maxDimension, ctx.signal), `${baseName(image.name)}-compressed`, format, quality, ctx.signal);
    const source = files[index];
    if (item.blob.size >= source.size) {
      // Never hand back a larger file. The original bytes are the smallest result.
      encoded.push({ name: source.name, blob: source });
      if (index === 0) keptOriginal = true;
    } else {
      encoded.push(item);
    }
    report(ctx, 20 + ((index + 1) / images.length) * 75, `Compressed ${index + 1}/${images.length}`);
  }
  // One image: its real format. Two or more: one ZIP. This follows the mode rule.
  if (encoded.length > 1) {
    const zip = await buildZip(encoded, ctx.signal, ctx);
    const totalOriginal = files.reduce((sum, f) => sum + f.size, 0);
    return {
      files: [{ name: "compressed-images.zip", blob: zip }],
      notice: notice ?? (zip.size >= totalOriginal ? "Re-encoding did not reduce these images. Original files are included unchanged." : undefined),
    };
  }
  const file = encoded[0];
  const ratio = Math.round((file.blob.size / Math.max(1, files[0].size)) * 100);
  return {
    files: [file],
    preview: { kind: "image", data: file.blob, mime: file.blob.type, caption: file.name },
    metadata: {
      originalBytes: files[0].size, compressedBytes: file.blob.size,
      percentOfOriginal: ratio, quality, format: keptOriginal ? sourceFormatOf(files[0]) : format,
    },
    notice: keptOriginal ? "Original is already smaller. The original file is returned unchanged." : notice,
  };
};
export default impl;
