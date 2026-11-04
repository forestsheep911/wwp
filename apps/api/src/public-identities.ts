import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, copyFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { publicEntityPath, type PublicIdentity, type PublicEntityKind } from "@wwpdw/shared";
import { AzurePublicIdentityStorage, PublicIdentityConflict, type PublicIdentityRegistry, type PublicIdentityStorage } from "@wwpdw/cache-store";
export interface IdentityCandidate { kind: PublicEntityKind; key: string; title: string; aliases?: string[] }
type Registry = PublicIdentityRegistry;
/** Durable identity registry, separate from disposable indexes. Serialized writes and atomic replacement. */
export class PublicIdentityStore {
  private queue: Promise<unknown> = Promise.resolve();
  private state?: Registry;
  constructor(readonly filename: string, private readonly storage?: PublicIdentityStorage) {}
  private async readLocal(): Promise<Registry> {
    try { return JSON.parse(await readFile(this.filename, "utf8")); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error; return { version: 1, entries: [] }; }
  }
  sync(candidates: IdentityCandidate[]): Promise<PublicIdentity[]> {
    const task = this.queue.then(() => this.synchronize(candidates));
    this.queue = task.catch(() => undefined);
    return task;
  }

  private async synchronize(candidates: IdentityCandidate[]) {
    for (let attempt = 0; attempt < 8; attempt++) {
      // Re-read shared storage so another replica's IDs always win over a
      // stale memory snapshot. Storage outages must never mint replacement IDs.
      const stored = await this.storage?.read();
      const current = this.storage ? stored?.value ?? await this.readLocal() : this.state ?? await this.readLocal();
      validateRegistry(current);
      const { next, active } = reconcile(current, candidates);
      if (this.storage) {
        if (!stored || JSON.stringify(next) !== JSON.stringify(current)) {
          try { await this.storage.write(next, stored?.etag); }
          catch (error) { if (error instanceof PublicIdentityConflict) continue; throw error; }
        }
      } else if (JSON.stringify(next) !== JSON.stringify(current)) {
        await mkdir(path.dirname(this.filename), { recursive: true });
        try { await copyFile(this.filename, `${this.filename}.bak`); }
        catch (error) { if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error; }
        const temp = `${this.filename}.${process.pid}.tmp`;
        await writeFile(temp, JSON.stringify(next), "utf8");
        await rename(temp, this.filename);
        this.state = next;
      }
      return active;
    }
    throw new Error("Public identity registry remained busy; retry the request");
  }
}

function reconcile(current: Registry, candidates: IdentityCandidate[]) {
  const next: Registry = structuredClone(current);
  const active: PublicIdentity[] = [];
  const lookup = new Map<string, PublicIdentity>();
  const removed = new Set<PublicIdentity>();
  const added: PublicIdentity[] = [];
  const index = (entry: PublicIdentity) => { for (const key of [entry.key, entry.id, ...entry.aliases]) lookup.set(`${entry.kind}:${key}`, entry); };
  next.entries.forEach(index);
  for (const candidate of candidates) {
    const keys = new Set([candidate.key, ...(candidate.aliases ?? [])]);
    const matches = [...new Set([...keys].map(key => lookup.get(`${candidate.kind}:${key}`)).filter((entry): entry is PublicIdentity => Boolean(entry)))];
    // Multiple prior public identities can converge only through explicit catalog aliases.
    const entry = matches[0] ?? { kind: candidate.kind, id: `${{ work: "w", person: "p", video: "v" }[candidate.kind]}_${randomUUID().replaceAll("-", "")}`, key: candidate.key, title: candidate.title, path: "", aliases: [] };
    entry.aliases = [...new Set([...entry.aliases, entry.key, ...keys, ...matches.flatMap(e => [e.id, e.key, ...e.aliases])])].filter(key => key !== entry.id && key !== candidate.key);
    entry.key = candidate.key; entry.title = candidate.title;
    entry.path = publicEntityPath(entry.kind, entry.id, entry.title);
    for (const match of matches) if (match !== entry) removed.add(match);
    if (!matches.length) added.push(entry);
    index(entry); active.push(entry);
  }
  next.entries = [...next.entries, ...added].filter(entry => !removed.has(entry));
  validateRegistry(next);
  return { next, active: [...new Set(active.map(entry => lookup.get(`${entry.kind}:${entry.key}`)!))] };
}

export function validateRegistry(value: Registry) {
  if (value?.version !== 1 || !Array.isArray(value.entries)) throw new Error("Invalid public identity registry");
  const ids = new Set<string>();
  const aliases = new Map<string, string>();
  for (const entry of value.entries) {
    const prefix = { work: "w", person: "p", video: "v" }[entry.kind];
    if (!prefix || typeof entry.id !== "string" || !new RegExp(`^${prefix}_[a-zA-Z0-9]+$`).test(entry.id)
      || typeof entry.key !== "string" || !entry.key || typeof entry.title !== "string" || typeof entry.path !== "string"
      || !Array.isArray(entry.aliases) || entry.aliases.some(alias => typeof alias !== "string") || ids.has(entry.id)) {
      throw new Error("Invalid public identity registry entry");
    }
    ids.add(entry.id);
    for (const key of [entry.key, entry.id, ...entry.aliases]) {
      const alias = `${entry.kind}:${key}`;
      if (aliases.has(alias) && aliases.get(alias) !== entry.id) throw new Error("Conflicting public identity registry alias");
      aliases.set(alias, entry.id);
    }
  }
}

export function createPublicIdentityStore(filename: string) {
  // Cloud registries must outlive the container; local/home installs retain
  // their existing atomic file and backup behavior on Windows and macOS.
  return new PublicIdentityStore(filename, process.env.CACHE_BACKEND === "azure" ? new AzurePublicIdentityStorage() : undefined);
}
