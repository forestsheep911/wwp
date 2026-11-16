import type http from "node:http";

export const maximumJsonBodyBytes = 1024 * 1024;

export class HttpInputError extends Error {
  constructor(public readonly status: 400 | 413, message: string) {
    super(message);
    this.name = "HttpInputError";
  }
}

export async function readJsonObjectBody<T>(request: http.IncomingMessage): Promise<T> {
  const chunks: Buffer[] = [];
  let size = 0;
  // Returning from the default readable iterator destroys the socket before an
  // HTTP error can be sent. Leave it open for the router's 413 response.
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    const bytes = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += bytes.length;
    if (size > maximumJsonBodyBytes) {
      request.resume();
      throw new HttpInputError(413, "JSON request body is too large.");
    }
    chunks.push(bytes);
  }
  const raw = Buffer.concat(chunks, size).toString("utf8");
  if (!raw) return {} as T;
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    throw new HttpInputError(400, "Request body must contain valid JSON.");
  }
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpInputError(400, "Request body must be a JSON object.");
  }
  return value as T;
}
