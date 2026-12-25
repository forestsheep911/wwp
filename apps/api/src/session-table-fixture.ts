import type { TableTransaction } from "@azure/data-tables";

// Validate the whole batch before making any rows visible to concurrent tests.
export function applySessionBatch(rows: Map<string, Record<string, unknown>>, actions: TableTransaction["actions"], partitioned = true) {
  const writes = new Map<string, Record<string, unknown>>();
  for (const [op, row, , options] of actions) {
    const key = partitioned ? row.partitionKey + "/" + row.rowKey : row.rowKey;
    const current = rows.get(key);
    if (op === "create" && current) throw Object.assign(new Error("already exists"), { statusCode: 409 });
    if (op === "update" && (!current || !options?.etag || options.etag !== current.etag)) {
      throw Object.assign(new Error("stale row"), { statusCode: 412 });
    }
    writes.set(key, { ...row, etag: String(Number(current?.etag ?? 0) + 1) });
  }
  for (const [key, value] of writes) rows.set(key, value);
}
