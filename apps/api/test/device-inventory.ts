// Read-only preflight for pre-admission sessions. Never print rows or identifiers.
import { TableClient } from "@azure/data-tables";
import { AzureCliCredential } from "@azure/identity";
import { createHash } from "node:crypto";
import type { SessionRecord } from "../src/session-store.js";
import { memberDeviceLimit } from "../src/login-devices.js";

async function inventory(account: string, table: string) {
  if (
    !/^[a-z0-9]{3,24}$/.test(account) ||
    !/^[A-Za-z][A-Za-z0-9]{2,62}$/.test(table)
  )
    throw new Error();
  const client = new TableClient(
    "https://" + account + ".table.core.windows.net",
    table,
    new AzureCliCredential(),
    { retryOptions: { maxRetries: 0 } },
  );
  const now = Date.now();
  const generations = new Map<
    string,
    { generation: number; preservedSessionId?: string }
  >();
  const groups = new Map<string, Set<string>>();
  let sessions = 0,
    legacy = 0;
  for await (const row of client.listEntities<{ payload: string }>({
    queryOptions: {
      filter: "PartitionKey eq 'session-subject'",
      select: ["rowKey", "payload"],
    },
  })) {
    if (!row.rowKey) throw new Error();
    generations.set(row.rowKey, JSON.parse(row.payload));
  }
  for await (const row of client.listEntities<{ payload: string }>({
    queryOptions: {
      filter: "PartitionKey eq 'session' and revokedAt eq ''",
      select: ["payload"],
    },
  })) {
    const r: SessionRecord = JSON.parse(row.payload);
    if (
      r.subject.role !== "member" ||
      r.revokedAt ||
      Date.parse(r.idleExpiresAt) <= now ||
      Date.parse(r.absoluteExpiresAt) <= now
    )
      continue;
    if (r.pendingReplacement) throw new Error();
    const key = createHash("sha256")
      .update("member:" + r.subject.memberId)
      .digest("hex");
    const current = generations.get(key);
    if (
      (r.subjectGeneration ?? 0) !== (current?.generation ?? 0) &&
      current?.preservedSessionId !== r.id
    )
      continue;
    sessions++;
    if (!r.deviceId) legacy++;
    const devices = groups.get(key) ?? new Set<string>();
    devices.add(r.deviceId ?? r.id);
    groups.set(key, devices);
  }
  const counts = Array.from(groups.values(), (g) => g.size);
  console.log(
    JSON.stringify({
      asOf: new Date(now).toISOString(),
      sessions,
      legacy,
      accounts: counts.length,
      atLimit: counts.filter((n) => n === memberDeviceLimit).length,
      overLimit: counts.filter((n) => n > memberDeviceLimit).length,
    }),
  );
}

inventory(process.argv[2] ?? "", process.argv[3] ?? "").catch((error) => {
  console.error(
    "Inventory incomplete",
    error?.statusCode ?? "invalid input or unsupported session state",
  );
  process.exitCode = 1;
});
