import assert from "node:assert/strict";
import { test } from "node:test";

import {
  SIGNED_URL_BATCH_SIZE,
  createSignedUrlsByPath,
} from "../supabase/functions/_shared/create-signed-urls-batched.ts";

test("135 unique paths become 6 sequential Storage requests", async () => {
  const calls = [];
  let active = 0;
  let peak = 0;
  const signer = {
    async createSignedUrls(paths) {
      active += 1;
      peak = Math.max(peak, active);
      calls.push(paths);
      await Promise.resolve();
      active -= 1;
      return {
        error: null,
        data: paths.map((path) => ({ path, signedUrl: `signed:${path}` })),
      };
    },
  };
  const paths = [
    ...Array.from({ length: 135 }, (_, index) => `driver/${index}.webp`),
    "driver/1.webp",
  ];

  const result = await createSignedUrlsByPath(signer, paths, 900);

  assert.equal(SIGNED_URL_BATCH_SIZE, 25);
  assert.deepEqual(
    calls.map((call) => call.length),
    [25, 25, 25, 25, 25, 10],
  );
  assert.equal(peak, 1);
  assert.equal(result.size, 135);
  assert.equal(result.get("driver/134.webp"), "signed:driver/134.webp");
});

test("keeps successful URLs when a batch or individual path fails", async () => {
  let call = 0;
  const signer = {
    async createSignedUrls(paths) {
      call += 1;
      if (call === 2) return { data: null, error: new Error("storage unavailable") };
      return {
        error: null,
        data: paths.map((path, index) =>
          index === 1
            ? { path, signedUrl: null, error: "not found" }
            : { path, signedUrl: `signed:${path}` },
        ),
      };
    },
  };

  const result = await createSignedUrlsByPath(
    signer,
    Array.from({ length: 30 }, (_, index) => `photo/${index}.webp`),
    900,
  );

  assert.equal(result.get("photo/0.webp"), "signed:photo/0.webp");
  assert.equal(result.has("photo/1.webp"), false);
  assert.equal(result.has("photo/25.webp"), false);
  assert.equal(result.size, 24);
});
