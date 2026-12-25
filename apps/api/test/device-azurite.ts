// Run explicitly with node --import tsx apps/api/test/device-azurite.ts <azurite-table JS entry>.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, rm } from "node:fs/promises";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { AzureCliCredential } from "@azure/identity";
import { randomUUID } from "node:crypto";
import {
  AzureNamedKeyCredential,
  TableClient,
  TableServiceClient,
} from "@azure/data-tables";
import { DeviceLimitError } from "../src/login-devices.js";
import { createSessionStore } from "../src/session-store.js";

test("Azure Tables SDK: device admission and replacement across independent clients", async (t) => {
  if (process.argv[2] === "--live-isolated") {
    const account = process.argv[3];
    assert.match(account, /^[a-z0-9]{3,24}$/);
    const endpoint = "https://" + account + ".table.core.windows.net";
    const credential = new AzureCliCredential();
    const options = { retryOptions: { maxRetries: 0 } };
    const service = new TableServiceClient(endpoint, credential, options);
    const table = "wwpdevicecheck" + randomUUID().replaceAll("-", "");
    console.log("Isolated table", table);
    let created = false;
    t.after(async () => {
      if (!created) return;
      await service.deleteTable(table);
      for await (const entry of service.listTables({
        queryOptions: { filter: "TableName eq '" + table + "'" },
      })) {
        assert.notEqual(entry.name, table, "Test table cleanup not confirmed");
      }
      console.log("Verified isolated table cleanup");
    });
    await service.createTable(table, {
      onResponse: (response) => {
        created = response.status === 201 || response.status === 204;
      },
    });
    assert.ok(created, "Refusing to use an existing table");
    await checkDevices(
      () => new TableClient(endpoint, table, credential, options),
      false,
    );
    return;
  }
  assert.ok(process.argv[2], "Provide the local azurite-table JS entry");
  const account = "devicefixture";
  const key = randomBytes(64).toString("base64");
  const probe = createServer().listen(0, "127.0.0.1");
  await once(probe, "listening");
  const address = probe.address();
  probe.close();
  await once(probe, "close");
  assert.ok(address && typeof address !== "string");
  const { port } = address;
  const dir = await mkdtemp(join(tmpdir(), "wwp-azurite-"));
  const server = spawn(
    process.execPath,
    [
      resolve(process.argv[2]),
      "--tableHost",
      "127.0.0.1",
      "--tablePort",
      String(port),
      "--silent",
      "--skipApiVersionCheck",
      "--disableTelemetry",
    ],
    {
      cwd: dir,
      env: {
        SystemRoot: process.env.SystemRoot,
        HOME: dir,
        USERPROFILE: dir,
        TEMP: dir,
        TMP: dir,
        AZURITE_ACCOUNTS: account + ":" + key,
      },
      stdio: ["ignore", "pipe", "inherit"],
    },
  );
  const closed = once(server, "close");
  const stop = () => {
    if (server.exitCode === null && server.signalCode === null)
      server.kill("SIGKILL");
  };
  const interrupt = () => {
    process.exitCode = 130;
    stop();
  };
  process.once("exit", stop);
  process.once("SIGINT", interrupt);
  process.once("SIGTERM", interrupt);
  t.after(async () => {
    if (server.exitCode === null && server.signalCode === null)
      server.kill("SIGINT");
    const force = setTimeout(() => server.kill("SIGKILL"), 5000);
    try {
      await closed;
    } finally {
      clearTimeout(force);
      process.off("exit", stop);
      process.off("SIGINT", interrupt);
      process.off("SIGTERM", interrupt);
      await rm(dir, { recursive: true, force: true });
    }
  });
  await new Promise<void>((accept, reject) => {
    const timer = setTimeout(
      () => reject(new Error("Azurite startup timed out")),
      20000,
    );
    let output = "";
    server.stdout.on("data", (chunk) => {
      output += chunk;
      if (output.includes("successfully started on 127.0.0.1:" + port)) {
        clearTimeout(timer);
        accept();
      }
    });
    server.once("close", () => {
      clearTimeout(timer);
      reject(new Error("Azurite exited before startup"));
    });
  });
  const client = () =>
    new TableClient(
      "http://127.0.0.1:" + port + "/" + account,
      "sessions",
      new AzureNamedKeyCredential(account, key),
      { allowInsecureConnection: true, retryOptions: { maxRetries: 0 } },
    );
  await client().createTable();
  await checkDevices(client, true);
});

async function checkDevices(client: () => TableClient, stress: boolean) {
  const clients = [client(), client()];
  const stores = clients.map((tableClient) =>
    createSessionStore({ backend: "azure", tableClient }),
  );
  const member = {
    role: "member" as const,
    memberId: "test",
    memberName: "Test",
  };
  const login = (device: string, index = 0, choice?: string) =>
    stores[index].create(
      member,
      {},
      undefined,
      { device, installation: device },
      choice,
    );
  const phone = await login("phone");
  const same = await login("phone", 1);
  const tv = await login("tv");
  const contenders = ["web", "tablet"];
  // Force both requests to read the same available slot before either writes.
  // All reads, conditional writes and conflicts still go through the real SDK.
  let arrived = 0;
  let conflicts = 0;
  let release!: () => void;
  const barrier = new Promise<void>((resolve) => {
    release = resolve;
  });
  const timeout = setTimeout(release, 5000);
  for (const table of clients) {
    const submit = table.submitTransaction.bind(table);
    table.submitTransaction = async (...args) => {
      table.submitTransaction = submit;
      if (++arrived === 2) release();
      await barrier;
      try {
        return await submit(...args);
      } catch (error) {
        if ((error as { statusCode?: number }).statusCode === 412) conflicts++;
        throw error;
      }
    };
  }
  const results = await Promise.allSettled(
    contenders.map((name, i) => login(name, i)),
  );
  clearTimeout(timeout);
  assert.equal(arrived, 2);
  assert.equal(conflicts, 1);
  const lost = results.findIndex((r) => r.status === "rejected");
  const blocked = results[lost];
  assert.ok(
    blocked?.status === "rejected" &&
      blocked.reason instanceof DeviceLimitError,
  );
  const winner = results[1 - lost];
  assert.ok(winner.status === "fulfilled");
  const prompt: DeviceLimitError = blocked.reason;
  assert.equal(prompt.devices.length, 3);
  const token = prompt.devices.find((d) => d.device === "phone")!.replaceDevice;
  const replacement = await login(contenders[lost], lost, token);
  for (const store of stores) {
    assert.equal(await store.authenticate(phone.cookieValue), undefined);
    assert.equal(await store.authenticate(same.cookieValue), undefined);
    assert.ok(await store.authenticate(winner.value.cookieValue));
    assert.ok(await store.authenticate(tv.cookieValue));
    assert.ok(await store.authenticate(replacement.cookieValue));
    assert.equal(
      (await store.devices(member, replacement.id)).filter((d) => d.activeCount)
        .length,
      3,
    );
  }
  await stores[0].revokeDevice(member, tv.record.deviceId!, replacement.id);
  assert.equal(await stores[1].authenticate(tv.cookieValue), undefined);
  const desktop = await login("desktop", 1);
  const admin = { role: "admin" as const };
  for (const device of ["desktop", "phone", "web", "tablet"]) {
    await stores[0].create(admin, {}, undefined, {
      device,
      installation: device,
    });
  }
  assert.equal((await stores[1].listForSubject(admin)).length, 4);
  assert.equal((await stores[1].listForSubject(member)).length, 3);

  if (!stress) return;
  // A single installation can outgrow the Azure transaction operation limit.
  const many = [desktop];
  while (many.length < 198) many.push(await login("desktop", many.length % 2));
  let choice = "";
  await assert.rejects(login("large-replacement"), (error: unknown) => {
    assert.ok(error instanceof DeviceLimitError);
    choice = error.devices.find((d) => d.device === "desktop")!.replaceDevice;
    return true;
  });
  const submit = clients[0].submitTransaction.bind(clients[0]);
  let batches = 0;
  clients[0].submitTransaction = async (...args) => {
    assert.ok(args[0].length <= 100, "oversized transaction");
    if (++batches === 3) throw new Error("simulated interruption");
    return submit(...args);
  };
  await assert.rejects(
    login("large-replacement", 0, choice),
    /simulated interruption/,
  );
  clients[0].submitTransaction = submit;
  for (const session of many)
    assert.ok(await stores[1].authenticate(session.cookieValue));
  // If the selected device signs in again during preparation, committing
  // the earlier prompt must fail and the existing sessions must survive.
  clients[0].submitTransaction = async (...args) => {
    clients[0].submitTransaction = submit;
    const result = await submit(...args);
    many.push(await login("desktop", 1));
    return result;
  };
  await assert.rejects(
    login("large-replacement", 0, choice),
    (error: unknown) => {
      assert.ok(error instanceof DeviceLimitError);
      const refreshed = error.devices.find(
        (d) => d.device === "desktop",
      )!.replaceDevice;
      assert.notEqual(refreshed, choice);
      choice = refreshed;
      return true;
    },
  );
  for (const session of many)
    assert.ok(await stores[1].authenticate(session.cookieValue));
  const admitted = await login("large-replacement", 1, choice);
  for (const session of many)
    assert.equal(await stores[0].authenticate(session.cookieValue), undefined);
  assert.ok(await stores[0].authenticate(admitted.cookieValue));
  assert.ok(await stores[0].authenticate(winner.value.cookieValue));
  assert.ok(await stores[0].authenticate(replacement.cookieValue));
  assert.equal((await stores[0].listForSubject(member)).length, 3);
  const history = await stores[0].devices(member, admitted.id);
  assert.equal(history.find((d) => d.device === "desktop")?.activeCount, 0);
  await stores[1].revokeDevice(
    member,
    admitted.record.deviceId!,
    winner.value.id,
  );
  const fresh = await login("desktop");
  assert.ok(await stores[1].authenticate(fresh.cookieValue));
  assert.equal(await stores[1].authenticate(desktop.cookieValue), undefined);
  const returned = await stores[1].devices(member, fresh.id);
  assert.equal(returned.find((d) => d.device === "desktop")?.activeCount, 1);
}
