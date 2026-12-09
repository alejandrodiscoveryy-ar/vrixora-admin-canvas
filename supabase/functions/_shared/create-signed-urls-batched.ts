export const SIGNED_URL_BATCH_SIZE = 25;

type SignedUrlEntry = {
  path?: string | null;
  signedUrl?: string | null;
  error?: unknown;
};

type StorageBucketSigner = {
  createSignedUrls: (
    paths: string[],
    expiresIn: number,
  ) => Promise<{ data: SignedUrlEntry[] | null; error: unknown }>;
};

/**
 * Signs unique Storage paths in small, sequential batches. A failed batch or
 * item is omitted so callers can preserve their public fallback per asset.
 */
export async function createSignedUrlsByPath(
  signer: StorageBucketSigner,
  paths: string[],
  expiresIn: number,
  batchSize = SIGNED_URL_BATCH_SIZE,
): Promise<Map<string, string>> {
  const uniquePaths = Array.from(new Set(paths.map((path) => path.trim()).filter(Boolean)));
  const signedByPath = new Map<string, string>();

  for (let offset = 0; offset < uniquePaths.length; offset += batchSize) {
    const batch = uniquePaths.slice(offset, offset + batchSize);
    const { data, error } = await signer.createSignedUrls(batch, expiresIn);
    if (error || !Array.isArray(data)) continue;

    data.forEach((entry, index) => {
      if (entry?.error || typeof entry?.signedUrl !== "string" || !entry.signedUrl) return;
      const path = typeof entry.path === "string" && entry.path ? entry.path : batch[index];
      if (path) signedByPath.set(path, entry.signedUrl);
    });
  }

  return signedByPath;
}
