import { afterEach, expect, test } from "bun:test";
import { mkdtemp, readdir, readFile, rm, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";

import { Held, backup } from "./backup.ts";

const dirs: string[] = [];

afterEach(async () => {
  await Promise.all(
    dirs.splice(0).map(async (dir) => {
      await rm(dir, { recursive: true });
    }),
  );
});

const hours = (counts: Record<number, number>) =>
  Array.from({ length: 24 }, (_, at) => counts[at] ?? 0);

const server = async (times: Date[] = []) => {
  const dir = await mkdtemp(path.join(tmpdir(), "backup-"));
  dirs.push(dir);
  const fetch = backup(dir, "secret", () => times.shift() ?? new Date());

  const send = async (
    method: string,
    url: string,
    body: string | null = null,
    modified = 1_762_000_000,
    token = "secret",
  ) =>
    await fetch(
      new Request(`http://server${url}`, {
        method,
        body,
        headers: { authorization: `Bearer ${token}`, "x-modified": String(modified) },
      }),
    );

  return { dir, send, held: async () => Held.parse(await (await send("GET", "/")).json()) };
};

test("keeps a file with the size and time it was sent with, under its name", async () => {
  const { dir, send, held } = await server();
  expect(
    (await send("PUT", "/keyboard/support/typing-memory.json", "{}", 1_762_000_123)).status,
  ).toBe(204);
  expect(await held()).toEqual({ "keyboard/support/typing-memory.json": [2, 1_762_000_123] });
  expect(
    await readFile(path.join(dir, "mirror/keyboard/support/typing-memory.json"), "utf-8"),
  ).toBe("{}");
  expect((await stat(path.join(dir, "mirror/keyboard/support/typing-memory.json"))).mtimeMs).toBe(
    1_762_000_123_000,
  );
});

test("tailscale serve's /backup in the path names nothing", async () => {
  const { send, held } = await server();
  await send("PUT", "/backup/app/transcripts.jsonl", "a");
  expect(Object.keys(await held())).toEqual(["app/transcripts.jsonl"]);
});

test("a file sent with other contents keeps the one it replaces as a version, and one sent again unchanged keeps none", async () => {
  const { dir, send } = await server([
    new Date(2026, 10, 4, 4, 56, 5),
    new Date(2026, 10, 4, 5, 0, 0),
  ]);

  await send("PUT", "/app/transcripts.jsonl", "one");
  await send("PUT", "/app/transcripts.jsonl", "one\ntwo", 1_762_000_500);
  await send("PUT", "/app/transcripts.jsonl", "one\ntwo", 1_762_000_600);
  expect(await readFile(path.join(dir, "mirror/app/transcripts.jsonl"), "utf-8")).toBe("one\ntwo");
  expect(await readdir(path.join(dir, "versions"))).toEqual(["2026-11-04T045605"]);
  expect(
    await readFile(path.join(dir, "versions/2026-11-04T045605/app/transcripts.jsonl"), "utf-8"),
  ).toBe("one");
  expect((await stat(path.join(dir, "mirror/app/transcripts.jsonl"))).mtimeMs).toBe(
    1_762_000_600_000,
  );
});

test("the same file sent twice at once keeps both, the later one in place", async () => {
  const { dir, send } = await server();
  await send("PUT", "/keyboard/support/emoji-history.json", "a");

  const sent = await Promise.all(
    ["b", "c"].map(
      async (body) => (await send("PUT", "/keyboard/support/emoji-history.json", body)).status,
    ),
  );

  expect(sent).toEqual([204, 204]);
  expect(await readdir(path.join(dir, "incoming"))).toEqual([]);
  expect(await readdir(path.join(dir, "versions"))).toHaveLength(2);
  expect(
    await readFile(path.join(dir, "mirror/keyboard/support/emoji-history.json"), "utf-8"),
  ).toBe("c");
});

test("a slow upload keeps its place ahead of the next upload to the same file", async () => {
  const { dir, send } = await server();
  await send("PUT", "/keyboard/support/emoji-history.json", "a");
  const fetch = backup(dir, "secret");
  const waiting = Promise.withResolvers<undefined>();
  const reading = Promise.withResolvers<undefined>();

  const body = new ReadableStream<Uint8Array>({
    async pull(controller) {
      reading.resolve(undefined);
      await waiting.promise;
      controller.enqueue(new TextEncoder().encode("b"));
      controller.close();
    },
  });

  const put = async (contents: BodyInit) =>
    await fetch(
      new Request("http://server/keyboard/support/emoji-history.json", {
        method: "PUT",
        body: contents,
        headers: { authorization: "Bearer secret", "x-modified": "1762000000" },
      }),
    );

  const first = put(body);
  await reading.promise;
  const second = put("c");

  const overtook = await Promise.race([second.then(() => true), Bun.sleep(100).then(() => false)]);

  waiting.resolve(undefined);
  const responses = await Promise.all([first, second]);

  expect(overtook).toBe(false);
  expect(responses.map((response) => response.status)).toEqual([204, 204]);
  expect(await readdir(path.join(dir, "incoming"))).toEqual([]);
  expect(await readdir(path.join(dir, "versions"))).toHaveLength(2);
  expect(
    await readFile(path.join(dir, "mirror/keyboard/support/emoji-history.json"), "utf-8"),
  ).toBe("c");
});

test("takes nothing without the token, outside its folder, or without a time", async () => {
  const { send, held } = await server();
  expect((await send("GET", "/", null, 0, "wrong")).status).toBe(401);
  expect((await send("PUT", "/app/x", "a", 1, "wrong")).status).toBe(401);
  expect((await send("PUT", "/app/..%2F..%2Fx", "a")).status).toBe(400);
  expect((await send("PUT", "/", "a")).status).toBe(400);
  expect((await send("PUT", "/app/x", "a", Number.NaN)).status).toBe(400);
  expect((await send("DELETE", "/app/x")).status).toBe(400);
  expect(await held()).toEqual({});
});

test("an interrupted upload removes only its incomplete staging file and permits the next upload", async () => {
  const { dir, send } = await server();
  await send("PUT", "/app/synthetic.txt", "original synthetic");
  const fetch = backup(dir, "secret");
  const interruption = new Error("synthetic upload interruption");

  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      controller.enqueue(new TextEncoder().encode("incomplete synthetic"));
    },
    pull(controller) {
      controller.error(interruption);
    },
  });

  const put = async (contents: BodyInit) =>
    await fetch(
      new Request("http://server/app/synthetic.txt", {
        method: "PUT",
        body: contents,
        headers: { authorization: "Bearer secret", "x-modified": "1762000000" },
      }),
    );

  const [failure] = await Promise.allSettled([put(body)]);
  expect(failure).toEqual({ status: "rejected", reason: interruption });
  expect(await readFile(path.join(dir, "mirror/app/synthetic.txt"), "utf-8")).toBe(
    "original synthetic",
  );
  expect(await readdir(path.join(dir, "incoming"))).toEqual([]);
  expect((await put("next synthetic")).status).toBe(204);
  expect(await readFile(path.join(dir, "mirror/app/synthetic.txt"), "utf-8")).toBe(
    "next synthetic",
  );
  expect(await readdir(path.join(dir, "versions"))).toHaveLength(1);
});

test("a missing or blank modified time is rejected before storing a file", async () => {
  const { dir, held } = await server();
  const fetch = backup(dir, "secret");

  const statuses = await Promise.all(
    [null, "", " "].map(async (modified, index) => {
      const headers = new Headers({ authorization: "Bearer secret" });

      if (modified !== null) {
        headers.set("x-modified", modified);
      }

      return (
        await fetch(
          new Request(`http://server/app/untimed-${index}.txt`, {
            method: "PUT",
            body: "synthetic",
            headers,
          }),
        )
      ).status;
    }),
  );

  expect(statuses).toEqual([400, 400, 400]);
  expect(await held()).toEqual({});
});

test("gives back nothing the phone or the Mac sent", async () => {
  const { send } = await server();
  await send("PUT", "/mac/typing-stats.json", "{}");
  await send("PUT", "/app/transcripts.jsonl", "private");
  expect((await send("GET", "/app/transcripts.jsonl")).status).toBe(404);
  expect((await send("GET", "/mac/typing-stats.json")).status).toBe(404);
  expect((await send("GET", "/personal/..%2Fapp/transcripts.jsonl")).status).toBe(404);
  expect((await send("GET", "/personal/missing.json")).status).toBe(404);
  await send("PUT", "/personal/en.network", "net");
  expect((await send("GET", "/personal/en.network", null, 0, "wrong")).status).toBe(401);
});

test("gives back what it made for the iPhone, under personal/", async () => {
  const { send } = await server();
  await send("PUT", "/personal/en.network", "net", 1_762_000_321);
  const personal = await send("GET", "/backup/personal/en.network");
  expect(await personal.text()).toBe("net");
  expect(new Date(personal.headers.get("last-modified") ?? "").getTime()).toBe(1_762_000_321_000);
  expect((await send("GET", "/personal/../app/x")).status).toBe(404);
});

test("a file replaced twice in one second keeps both versions, the first where --at finds it first", async () => {
  const second = new Date(2026, 10, 4, 4, 56, 5);
  const { dir, send } = await server([second, second, second]);
  await send("PUT", "/keyboard/support/typing-memory.json", "learned");
  await send("PUT", "/keyboard/support/typing-memory.json", "", 1_762_000_500);
  await send("PUT", "/keyboard/support/typing-memory.json", "{}", 1_762_000_600);
  await send("PUT", "/keyboard/support/typing-memory.json", "[]", 1_762_000_700);
  expect((await readdir(path.join(dir, "versions"))).toSorted()).toEqual([
    "2026-11-04T045605",
    "2026-11-04T045605.001",
    "2026-11-04T045605.002",
  ]);
  expect(
    await readFile(
      path.join(dir, "versions/2026-11-04T045605/keyboard/support/typing-memory.json"),
      "utf-8",
    ),
  ).toBe("learned");
  expect(
    await readFile(
      path.join(dir, "versions/2026-11-04T045605.001/keyboard/support/typing-memory.json"),
      "utf-8",
    ),
  ).toBe("");
  expect(
    await readFile(
      path.join(dir, "versions/2026-11-04T045605.002/keyboard/support/typing-memory.json"),
      "utf-8",
    ),
  ).toBe("{}");
  expect(
    await readFile(path.join(dir, "mirror/keyboard/support/typing-memory.json"), "utf-8"),
  ).toBe("[]");
});

test("gives Keystroke the iPhone's typing and dictation as counts by day and hour, never their text", async () => {
  const { send } = await server();

  const hour = {
    day: "2026-11-05",
    hour: 17,
    app: "ph.telegra.Telegraph",
    seconds: 5.5,
    tally: {
      words: 6,
      characters: 26,
      keys: 27,
      deletes: 1,
      corrected: 0,
      picked: 0,
      emoji: 0,
      undone: 0,
    },
  };

  await send(
    "PUT",
    "/group/Library/typing.jsonl",
    `${JSON.stringify(hour)}\n${JSON.stringify({ ...hour, hour: 18 })}\n`,
  );
  const said = new Date(2026, 10, 5, 9, 30).getTime() / 1000 - Date.UTC(2001, 0, 1) / 1000;
  await send(
    "PUT",
    "/app/transcripts.jsonl",
    `${JSON.stringify({ date: said, seconds: 3, text: "secret words here", typed: true })}\n`,
  );
  const response = await send("GET", "/iphone/typing-stats.json");
  const text = await response.text();
  expect(text).not.toContain("secret");

  expect(JSON.parse(text)).toMatchObject({
    days: {
      "2026-11-05": {
        typed: {
          keystrokes: 54,
          chars: 52,
          words: 12,
          backspaces: 2,
          activeMs: 11_000,
          hourChars: hours({ 17: 26, 18: 26 }),
        },
        voice: {
          words: 3,
          chars: 17,
          timedChars: 17,
          timedMs: 3000,
          inserts: 1,
          hourChars: hours({ 9: 17 }),
        },
      },
    },
    sources: { iikb: { words: 3, inserts: 1 } },
  });
});

test("an iPad's files go to a backup of their own, said back in the listing, and it still gets what the server gives", async () => {
  const { dir, send } = await server();
  dirs.push(`${dir}-ipad`);
  await send("PUT", "/app/transcripts.jsonl", "iphone");
  await send("PUT", "/personal/en.network", "net");

  const ipad = async (method: string, url: string, body: string | null = null) =>
    await backup(
      dir,
      "secret",
    )(
      new Request(`http://server${url}`, {
        method,
        body,
        headers: { authorization: "Bearer secret", "x-modified": "1762000000", "x-device": "iPad" },
      }),
    );

  expect((await ipad("PUT", "/app/transcripts.jsonl", "ipad")).status).toBe(204);
  expect(await readFile(path.join(dir, "mirror/app/transcripts.jsonl"), "utf-8")).toBe("iphone");
  expect(await readFile(path.join(`${dir}-ipad`, "mirror/app/transcripts.jsonl"), "utf-8")).toBe(
    "ipad",
  );
  const listing = await ipad("GET", "/");
  expect(listing.headers.get("x-device")).toBe("iPad");
  expect(Object.keys(Held.parse(await listing.json())).toSorted()).toEqual([
    "app/transcripts.jsonl",
    "personal/en.network",
  ]);
  expect(await (await ipad("GET", "/personal/en.network")).text()).toBe("net");
  expect((await send("GET", "/")).headers.get("x-device")).toBe("iPhone");
});
