import { DefaultAzureCredential } from "@azure/identity";
import { BlobServiceClient, type BlockBlobClient } from "@azure/storage-blob";
import type { PublicIdentity } from "@wwpdw/shared";

export interface PublicIdentityRegistry { version: 1; entries: PublicIdentity[] }
export interface PublicIdentityStorage {
  read(): Promise<{ value: PublicIdentityRegistry; etag: string } | undefined>;
  write(value: PublicIdentityRegistry, etag?: string): Promise<void>;
}
export class PublicIdentityConflict extends Error {}

/** Private, shared registry. Conditional writes protect IDs across API replicas. */
export class AzurePublicIdentityStorage implements PublicIdentityStorage {
  private readonly blob: Pick<BlockBlobClient, "download" | "uploadData">;
  private readonly createContainer: () => Promise<unknown>;
  private ready?: Promise<unknown>;

  constructor(options: {
    blob?: Pick<BlockBlobClient, "download" | "uploadData">;
    createContainer?: () => Promise<unknown>;
    blobName?: string;
  } = {}) {
    if (options.blob) {
      this.blob = options.blob;
      this.createContainer = options.createContainer ?? (async () => {});
    } else {
      const connection = process.env.AZURE_STORAGE_CONNECTION_STRING;
      const service = connection ? BlobServiceClient.fromConnectionString(connection) : new BlobServiceClient(
        `https://${process.env.AZURE_STORAGE_ACCOUNT_NAME ?? "stwwcachee9219db7"}.blob.core.windows.net`,
        new DefaultAzureCredential()
      );
      const container = service.getContainerClient("public-identities");
      this.blob = container.getBlockBlobClient(options.blobName ?? "registry.json");
      this.createContainer = () => container.createIfNotExists();
    }
  }

  private async ensureReady() {
    this.ready ??= this.createContainer().catch(error => { this.ready = undefined; throw error; });
    await this.ready;
  }

  async read() {
    try {
      const response = await this.blob.download();
      if (!response.etag || !response.readableStreamBody) throw new Error("Public identity registry download is incomplete");
      const chunks: Buffer[] = [];
      for await (const chunk of response.readableStreamBody) chunks.push(Buffer.from(chunk));
      return { value: JSON.parse(Buffer.concat(chunks).toString("utf8")) as PublicIdentityRegistry, etag: response.etag };
    } catch (error) {
      if ((error as { statusCode?: number }).statusCode === 404) return undefined;
      throw error;
    }
  }

  async write(value: PublicIdentityRegistry, etag?: string) {
    await this.ensureReady();
    try {
      await this.blob.uploadData(Buffer.from(JSON.stringify(value)), {
        conditions: etag ? { ifMatch: etag } : { ifNoneMatch: "*" },
        blobHTTPHeaders: { blobContentType: "application/json", blobCacheControl: "private, no-store" }
      });
    } catch (error) {
      if ([409, 412].includes((error as { statusCode?: number }).statusCode ?? 0)) throw new PublicIdentityConflict("Public identity registry changed");
      throw error;
    }
  }
}
