// ============================================================================
// Binary Image Magic-Bytes Validator & Metadata (EXIF/GPS/XMP/IPTC) Stripper
// Supports static JPEG, PNG (with CRC-32 verification), and static WebP
// strictly by binary signatures (zero trust in client MIME or filename).
// ============================================================================

export type AllowedImageMime = "image/jpeg" | "image/png" | "image/webp";
export type AllowedImageExt = "jpg" | "png" | "webp";

export interface StrippedImage {
  bytes: Uint8Array;
  mimeType: AllowedImageMime;
  ext: AllowedImageExt;
  width: number;
  height: number;
}

export class ImageValidationError extends Error {
  readonly status: number;

  constructor(message: string, status = 400) {
    super(message);
    this.name = "ImageValidationError";
    this.status = status;
  }
}

const MAX_DIMENSION = 8192;
const MAX_PIXELS = 33_554_432; // 32 MP decompression-bomb guard

const PNG_SIGNATURE = new Uint8Array([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
]);

// Strict allowlist of safe non-IHDR PNG chunks (IHDR is handled exclusively once at start;
// drops eXIf, tEXt, iTXt, zTXt, tIME, iCCP, etc.)
const SAFE_PNG_CHUNKS = new Set([
  "PLTE",
  "IDAT",
  "IEND",
  "tRNS",
  "sRGB",
  "gAMA",
  "cHRM",
]);

// Strict allowlist of STATIC WebP RIFF chunks (rejects ANIM, ANMF, ICCP; drops EXIF, XMP )
const SAFE_WEBP_CHUNKS = new Set(["VP8 ", "VP8L", "VP8X", "ALPH"]);

// Precomputed IEEE 802.3 / ISO 3309 CRC-32 lookup table (polynomial 0xEDB88320)
const CRC32_TABLE = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) {
    c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  CRC32_TABLE[n] = c >>> 0;
}

function crc32(bytes: Uint8Array, start: number, length: number): number {
  let crc = 0xffffffff;
  const end = start + length;
  for (let i = start; i < end; i++) {
    crc = CRC32_TABLE[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function readUint16BE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] << 8) | bytes[offset + 1];
}

function readUint32BE(bytes: Uint8Array, offset: number): number {
  return (
    ((bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3]) >>> 0
  );
}

function readUint32LE(bytes: Uint8Array, offset: number): number {
  return (
    (bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24)) >>> 0
  );
}

function writeUint32LE(buf: Uint8Array, offset: number, value: number): void {
  buf[offset] = value & 0xff;
  buf[offset + 1] = (value >>> 8) & 0xff;
  buf[offset + 2] = (value >>> 16) & 0xff;
  buf[offset + 3] = (value >>> 24) & 0xff;
}

function readAscii4(bytes: Uint8Array, offset: number): string {
  return String.fromCharCode(
    bytes[offset],
    bytes[offset + 1],
    bytes[offset + 2],
    bytes[offset + 3],
  );
}

function validateDimensions(width: number, height: number): void {
  if (
    !Number.isInteger(width) ||
    !Number.isInteger(height) ||
    width < 1 ||
    height < 1 ||
    width > MAX_DIMENSION ||
    height > MAX_DIMENSION ||
    width * height > MAX_PIXELS
  ) {
    throw new ImageValidationError(
      `Image dimensions out of allowed bounds (${width}x${height})`,
    );
  }
}

function concatUint8Arrays(parts: Uint8Array[]): Uint8Array {
  let total = 0;
  for (const part of parts) {
    total += part.byteLength;
  }
  const out = new Uint8Array(total);
  let pos = 0;
  for (const part of parts) {
    out.set(part, pos);
    pos += part.byteLength;
  }
  return out;
}

function isJpeg(bytes: Uint8Array): boolean {
  return (
    bytes.byteLength >= 4 &&
    bytes[0] === 0xff &&
    bytes[1] === 0xd8 &&
    bytes[2] === 0xff
  );
}

function isPng(bytes: Uint8Array): boolean {
  if (bytes.byteLength < 24) return false;
  for (let i = 0; i < PNG_SIGNATURE.length; i++) {
    if (bytes[i] !== PNG_SIGNATURE[i]) return false;
  }
  return true;
}

function isWebp(bytes: Uint8Array): boolean {
  return (
    bytes.byteLength >= 20 &&
    readAscii4(bytes, 0) === "RIFF" &&
    readAscii4(bytes, 8) === "WEBP"
  );
}

function verifyPngChunkCrc(
  bytes: Uint8Array,
  chunkOffset: number,
  dataLength: number,
  chunkType: string,
): void {
  const expectedCrc = readUint32BE(bytes, chunkOffset + 8 + dataLength);
  const actualCrc = crc32(bytes, chunkOffset + 4, 4 + dataLength);
  if (actualCrc !== expectedCrc) {
    throw new ImageValidationError(
      `Invalid PNG CRC-32 checksum in ${chunkType} chunk`,
    );
  }
}

/**
 * Strips all APP1..APP15 (EXIF, GPS, XMP, IPTC, ICC, Adobe), COM comments,
 * JFIF embedded thumbnails, and trailing bytes after EOI.
 * Supports both baseline (SOF0) and multi-scan progressive (SOF2) JPEGs.
 */
export function stripJpeg(bytes: Uint8Array): StrippedImage {
  if (!isJpeg(bytes)) {
    throw new ImageValidationError("Invalid JPEG header");
  }

  const out: Uint8Array[] = [new Uint8Array([0xff, 0xd8])];
  let offset = 2;
  let seenSof = false;
  let seenSos = false;
  let seenEoi = false;
  let width = 0;
  let height = 0;

  while (offset < bytes.byteLength) {
    if (bytes[offset] !== 0xff) {
      throw new ImageValidationError("Malformed JPEG marker alignment");
    }

    // Skip optional 0xFF fill bytes before marker code
    while (offset < bytes.byteLength && bytes[offset] === 0xff) {
      offset++;
    }
    if (offset >= bytes.byteLength) {
      throw new ImageValidationError("Truncated JPEG marker");
    }

    const marker = bytes[offset++];

    // End of Image (EOI): stop immediately and discard any trailing polyglot bytes
    if (marker === 0xd9) {
      out.push(new Uint8Array([0xff, 0xd9]));
      seenEoi = true;
      break;
    }

    // Reject invalid standalone markers outside entropy stream
    if (
      marker === 0x00 ||
      marker === 0xd8 ||
      marker === 0x01 ||
      (marker >= 0xd0 && marker <= 0xd7)
    ) {
      throw new ImageValidationError(
        `Unexpected JPEG marker 0x${marker.toString(16)}`,
      );
    }

    if (offset + 2 > bytes.byteLength) {
      throw new ImageValidationError("Truncated JPEG segment length");
    }

    const segmentLength = readUint16BE(bytes, offset);
    if (segmentLength < 2 || offset + segmentLength > bytes.byteLength) {
      throw new ImageValidationError("Invalid JPEG segment length");
    }

    const segStart = offset;
    const segEnd = offset + segmentLength;

    if (marker === 0xda) {
      // Start of Scan (SOS)
      if (!seenSof) {
        throw new ImageValidationError("JPEG SOS encountered before SOF");
      }
      seenSos = true;
      out.push(new Uint8Array([0xff, 0xda]));
      out.push(bytes.subarray(segStart, segEnd));

      // Scan entropy-coded data up to the next non-stuffed, non-RST marker
      let pos = segEnd;
      let foundNextMarker = false;
      while (pos < bytes.byteLength) {
        if (bytes[pos] === 0xff) {
          if (pos + 1 >= bytes.byteLength) {
            throw new ImageValidationError("Truncated JPEG entropy stream");
          }
          const next = bytes[pos + 1];
          if (next === 0x00 || (next >= 0xd0 && next <= 0xd7)) {
            pos += 2;
            continue;
          }
          if (next === 0xff) {
            pos += 1;
            continue;
          }
          foundNextMarker = true;
          break;
        }
        pos++;
      }

      if (!foundNextMarker) {
        throw new ImageValidationError("JPEG missing EOI marker");
      }

      out.push(bytes.subarray(segEnd, pos));
      offset = pos;
      continue;
    }

    if (
      marker === 0xc0 ||
      marker === 0xc1 ||
      marker === 0xc2 ||
      marker === 0xc3
    ) {
      // SOF0 (Baseline), SOF1 (Extended), SOF2 (Progressive), SOF3 (Lossless)
      if (segmentLength < 8) {
        throw new ImageValidationError("Truncated JPEG SOF segment");
      }
      const h = readUint16BE(bytes, segStart + 3);
      const w = readUint16BE(bytes, segStart + 5);
      validateDimensions(w, h);
      width = w;
      height = h;
      seenSof = true;
      out.push(new Uint8Array([0xff, marker]));
      out.push(bytes.subarray(segStart, segEnd));
    } else if (marker === 0xe0) {
      // APP0: keep ONLY clean 16-byte JFIF header without embedded thumbnails
      const isJfif =
        segmentLength >= 16 &&
        bytes[segStart + 2] === 0x4a && // J
        bytes[segStart + 3] === 0x46 && // F
        bytes[segStart + 4] === 0x49 && // I
        bytes[segStart + 5] === 0x46 && // F
        bytes[segStart + 6] === 0x00;
      if (isJfif) {
        const cleanJfif = new Uint8Array(18);
        cleanJfif[0] = 0xff;
        cleanJfif[1] = 0xe0;
        cleanJfif[2] = 0x00;
        cleanJfif[3] = 0x10; // length = 16
        cleanJfif.set(bytes.subarray(segStart + 2, segStart + 14), 4);
        cleanJfif[16] = 0x00; // Xthumbnail = 0
        cleanJfif[17] = 0x00; // Ythumbnail = 0
        out.push(cleanJfif);
      }
    } else if (marker === 0xdb || marker === 0xc4 || marker === 0xdd) {
      // DQT (Quantization), DHT (Huffman), DRI (Restart Interval)
      out.push(new Uint8Array([0xff, marker]));
      out.push(bytes.subarray(segStart, segEnd));
    }
    // All other markers (0xE1..0xEF EXIF/GPS/XMP/IPTC, 0xFE COM, etc.) are dropped

    offset = segEnd;
  }

  if (!seenSof || !seenSos || !seenEoi || width < 1 || height < 1) {
    throw new ImageValidationError("Incomplete or malformed JPEG image");
  }

  return {
    bytes: concatUint8Arrays(out),
    mimeType: "image/jpeg",
    ext: "jpg",
    width,
    height,
  };
}

/**
 * Strips all metadata PNG chunks (eXIf, tEXt, iTXt, zTXt, tIME, iCCP, etc.),
 * rejects duplicate IHDR chunks, verifies IEEE 802.3 CRC-32 on every retained
 * chunk, and discards any trailing data after IEND.
 */
export function stripPng(bytes: Uint8Array): StrippedImage {
  if (!isPng(bytes)) {
    throw new ImageValidationError("Invalid PNG header");
  }

  const out: Uint8Array[] = [PNG_SIGNATURE];
  let offset = 8;
  let seenIhdr = false;
  let seenIdat = false;
  let seenIend = false;
  let width = 0;
  let height = 0;

  while (offset < bytes.byteLength) {
    if (offset + 12 > bytes.byteLength) {
      throw new ImageValidationError("Truncated PNG chunk header");
    }

    const length = readUint32BE(bytes, offset);
    if (length > 0x7fffffff || offset + 12 + length > bytes.byteLength) {
      throw new ImageValidationError("Invalid or truncated PNG chunk length");
    }

    const type = readAscii4(bytes, offset + 4);
    if (!/^[A-Za-z]{4}$/.test(type)) {
      throw new ImageValidationError("Invalid PNG chunk type");
    }

    const chunkTotal = 12 + length;

    if (!seenIhdr) {
      if (type !== "IHDR" || length !== 13) {
        throw new ImageValidationError(
          "PNG must start with a valid 13-byte IHDR chunk",
        );
      }
      verifyPngChunkCrc(bytes, offset, length, type);
      width = readUint32BE(bytes, offset + 8);
      height = readUint32BE(bytes, offset + 12);
      validateDimensions(width, height);
      seenIhdr = true;
      out.push(bytes.subarray(offset, offset + chunkTotal));
    } else if (type === "IHDR") {
      throw new ImageValidationError("Duplicate PNG IHDR chunk");
    } else if (type === "IEND") {
      if (length !== 0) {
        throw new ImageValidationError("Invalid non-empty PNG IEND chunk");
      }
      verifyPngChunkCrc(bytes, offset, length, type);
      out.push(bytes.subarray(offset, offset + chunkTotal));
      seenIend = true;
      break;
    } else {
      if (type === "IDAT") {
        seenIdat = true;
      }
      if (SAFE_PNG_CHUNKS.has(type)) {
        verifyPngChunkCrc(bytes, offset, length, type);
        out.push(bytes.subarray(offset, offset + chunkTotal));
      }
      // All metadata/ancillary chunks (eXIf, tEXt, iTXt, zTXt, etc.) are dropped
    }

    offset += chunkTotal;
  }

  if (!seenIhdr || !seenIdat || !seenIend) {
    throw new ImageValidationError("Incomplete or malformed PNG image");
  }

  return {
    bytes: concatUint8Arrays(out),
    mimeType: "image/png",
    ext: "png",
    width,
    height,
  };
}

/**
 * Validates strictly STATIC WebP images (VP8 / VP8L / VP8X / ALPH):
 *   - Rejects animated WebP (ANIM/ANMF chunks or VP8X animation flag 0x02)
 *   - Rejects ICCP color profile chunks and duplicate VP8X chunks
 *   - Strips EXIF and XMP metadata chunks
 *   - Clears ICCP (0x20) | EXIF (0x08) | XMP (0x04) | Animation (0x02) flags in VP8X
 *   - Recomputes exact RIFF container file size header
 */
export function stripWebp(bytes: Uint8Array): StrippedImage {
  if (!isWebp(bytes)) {
    throw new ImageValidationError("Invalid WebP header");
  }

  const riffSize = readUint32LE(bytes, 4);
  if (riffSize < 12 || 8 + riffSize > bytes.byteLength) {
    throw new ImageValidationError("Truncated or invalid WebP RIFF container");
  }

  const riffEnd = 8 + riffSize;
  const keptChunks: Uint8Array[] = [];
  let offset = 12;
  let seenVp8x = false;
  let seenImagePayload = false;
  let width = 0;
  let height = 0;

  while (offset < riffEnd) {
    if (offset + 8 > riffEnd) {
      throw new ImageValidationError("Truncated WebP chunk header");
    }

    const fourcc = readAscii4(bytes, offset);
    const chunkSize = readUint32LE(bytes, offset + 4);
    const dataStart = offset + 8;
    const dataEnd = dataStart + chunkSize;

    if (dataEnd > riffEnd) {
      throw new ImageValidationError(`Truncated WebP chunk: ${fourcc}`);
    }

    const pad = chunkSize & 1;
    const nextOffset = dataEnd + pad <= riffEnd ? dataEnd + pad : dataEnd;

    // Explicitly reject animated WebP; ICCP / EXIF / XMP are stripped by allowlist below
    if (fourcc === "ANIM" || fourcc === "ANMF") {
      throw new ImageValidationError("Animated WebP images are not allowed");
    }

    if (SAFE_WEBP_CHUNKS.has(fourcc)) {
      if (fourcc === "VP8X") {
        if (seenVp8x) {
          throw new ImageValidationError("Duplicate WebP VP8X chunk");
        }
        if (chunkSize !== 10) {
          throw new ImageValidationError("Invalid WebP VP8X chunk size");
        }
        seenVp8x = true;

        const clone = new Uint8Array(18);
        clone.set(bytes.subarray(offset, offset + 18), 0);

        // Reject animated WebP flagged in VP8X (bit 1 = 0x02)
        if ((clone[8] & 0x02) !== 0) {
          throw new ImageValidationError("Animated WebP images are not allowed");
        }

        // Clear ICCP (0x20) | EXIF (0x08) | XMP (0x04) | Animation (0x02) flags
        clone[8] &= ~(0x20 | 0x08 | 0x04 | 0x02);

        const canvasW = 1 + (clone[12] | (clone[13] << 8) | (clone[14] << 16));
        const canvasH = 1 + (clone[15] | (clone[16] << 8) | (clone[17] << 16));
        validateDimensions(canvasW, canvasH);
        width = canvasW;
        height = canvasH;
        keptChunks.push(clone);
      } else {
        if (fourcc === "VP8 ") {
          if (chunkSize < 10) {
            throw new ImageValidationError("Truncated WebP VP8 chunk");
          }
          // Check VP8 keyframe start code (0x9D 0x01 0x2A)
          if (
            (bytes[dataStart] & 0x01) !== 0 ||
            bytes[dataStart + 3] !== 0x9d ||
            bytes[dataStart + 4] !== 0x01 ||
            bytes[dataStart + 5] !== 0x2a
          ) {
            throw new ImageValidationError("Invalid WebP VP8 keyframe header");
          }
          const w = (bytes[dataStart + 6] | (bytes[dataStart + 7] << 8)) & 0x3fff;
          const h = (bytes[dataStart + 8] | (bytes[dataStart + 9] << 8)) & 0x3fff;
          validateDimensions(w, h);
          if (width === 0) {
            width = w;
            height = h;
          }
          seenImagePayload = true;
        } else if (fourcc === "VP8L") {
          if (chunkSize < 5 || bytes[dataStart] !== 0x2f) {
            throw new ImageValidationError("Invalid WebP VP8L lossless header");
          }
          const bits = readUint32LE(bytes, dataStart + 1);
          const w = (bits & 0x3fff) + 1;
          const h = ((bits >>> 14) & 0x3fff) + 1;
          validateDimensions(w, h);
          if (width === 0) {
            width = w;
            height = h;
          }
          seenImagePayload = true;
        }

        // Copy chunk header + payload + mandatory RIFF even-byte zero padding
        const outChunk = new Uint8Array(8 + chunkSize + pad);
        outChunk.set(bytes.subarray(offset, dataEnd), 0);
        if (pad === 1) {
          outChunk[8 + chunkSize] = 0x00;
        }
        keptChunks.push(outChunk);
      }
    }
    // EXIF, XMP , and any other metadata chunks are strictly dropped

    offset = nextOffset;
  }

  if (!seenImagePayload || width < 1 || height < 1) {
    throw new ImageValidationError("Incomplete or malformed WebP image");
  }

  let chunksTotal = 0;
  for (const c of keptChunks) {
    chunksTotal += c.byteLength;
  }

  const header = new Uint8Array(12);
  header.set([0x52, 0x49, 0x46, 0x46], 0); // "RIFF"
  writeUint32LE(header, 4, 4 + chunksTotal);
  header.set([0x57, 0x45, 0x42, 0x50], 8); // "WEBP"

  return {
    bytes: concatUint8Arrays([header, ...keptChunks]),
    mimeType: "image/webp",
    ext: "webp",
    width,
    height,
  };
}

/**
 * Inspects binary magic bytes (ignoring client MIME/filename), validates structure
 * and pixel dimensions, and strips all EXIF/GPS/XMP/IPTC metadata.
 */
export function stripImageMetadata(bytes: Uint8Array): StrippedImage {
  if (!bytes || bytes.byteLength === 0) {
    throw new ImageValidationError("Empty image payload");
  }

  if (isJpeg(bytes)) {
    return stripJpeg(bytes);
  }
  if (isPng(bytes)) {
    return stripPng(bytes);
  }
  if (isWebp(bytes)) {
    return stripWebp(bytes);
  }

  throw new ImageValidationError(
    "Unsupported image format; only valid static JPEG, PNG, and WebP binaries are accepted",
  );
}
