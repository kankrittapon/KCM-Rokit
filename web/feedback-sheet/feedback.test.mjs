import { test, beforeEach, afterEach } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import feedback from "../worktree/api/feedback.mjs";

const SHEET_URL = "https://script.google.test/exec";
const SECRET = "test-secret-value";
const ORIGINAL_ENV = {
  url: process.env.FEEDBACK_SHEET_URL,
  secret: process.env.FEEDBACK_SECRET
};
const ORIGINAL_FETCH = globalThis.fetch;
const ORIGINAL_SET_TIMEOUT = globalThis.setTimeout;

function post(body, headers = {}) {
  return new Request("https://example.test/api/feedback", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body)
  });
}

function stubFetch(handler) {
  const calls = [];
  globalThis.fetch = async (url, init) => {
    const parsedBody = init && init.body ? JSON.parse(init.body) : null;
    calls.push({ url, init, body: parsedBody });
    if (handler) return handler(url, init, calls.length);
    return new Response(JSON.stringify({ ok: true }), { status: 200 });
  };
  return calls;
}

function expectedSender(ip) {
  return createHmac("sha256", SECRET).update(ip).digest("hex");
}

beforeEach(() => {
  process.env.FEEDBACK_SHEET_URL = SHEET_URL;
  process.env.FEEDBACK_SECRET = SECRET;
});

afterEach(() => {
  globalThis.fetch = ORIGINAL_FETCH;
  globalThis.setTimeout = ORIGINAL_SET_TIMEOUT;
  if (ORIGINAL_ENV.url === undefined) delete process.env.FEEDBACK_SHEET_URL;
  else process.env.FEEDBACK_SHEET_URL = ORIGINAL_ENV.url;
  if (ORIGINAL_ENV.secret === undefined) delete process.env.FEEDBACK_SECRET;
  else process.env.FEEDBACK_SECRET = ORIGINAL_ENV.secret;
});

test("api: message length boundaries 4/5/1000/1001", async () => {
  let calls = stubFetch();
  let res = await feedback.fetch(post({ message: "a".repeat(4) }));
  assert.equal(res.status, 400);
  assert.equal(calls.length, 0);

  res = await feedback.fetch(post({ message: "a".repeat(5) }));
  assert.equal(res.status, 201);
  assert.deepEqual(await res.json(), { ok: true });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].body.message, "a".repeat(5));

  res = await feedback.fetch(post({ message: "a".repeat(1000) }));
  assert.equal(res.status, 201);
  assert.equal(calls.length, 2);

  res = await feedback.fetch(post({ message: "a".repeat(1001) }));
  assert.equal(res.status, 400);
  assert.equal(calls.length, 2);
});

test("api: optional fields boundaries and extra fields dropped", async () => {
  const calls = stubFetch();
  let res = await feedback.fetch(post({
    message: "hello",
    name: "n".repeat(40),
    topic: "t".repeat(80),
    extra: "drop me"
  }));
  assert.equal(res.status, 201);
  assert.deepEqual(Object.keys(calls[0].body).sort(), ["message", "name", "secret", "sender", "topic"]);
  assert.equal(calls[0].body.name, "n".repeat(40));
  assert.equal(calls[0].body.topic, "t".repeat(80));

  res = await feedback.fetch(post({ message: "hello", name: "n".repeat(41) }));
  assert.equal(res.status, 400);
  res = await feedback.fetch(post({ message: "hello", topic: "t".repeat(81) }));
  assert.equal(res.status, 400);
  assert.equal(calls.length, 1);
});

test("api: body over 8 KB is rejected by actual size", async () => {
  const calls = stubFetch();
  const big = { message: "hello", extra: "x".repeat(9000) };
  const res = await feedback.fetch(post(big, { "Content-Length": "10" }));
  assert.equal(res.status, 413);
  assert.equal(calls.length, 0);
});

test("api: invalid JSON, wrong types and non-objects return 400", async () => {
  const calls = stubFetch();
  const bodies = [
    "{bad json",
    "null",
    "[]",
    "\"string\"",
    { message: "hello", name: 123 },
    { message: "hello", topic: 123 },
    { message: 123 }
  ];
  for (const body of bodies) {
    const res = await feedback.fetch(post(body));
    assert.equal(res.status, 400, `expected 400 for ${JSON.stringify(body)}`);
  }
  assert.equal(calls.length, 0);
});

test("api: origin mismatch rejected, same host accepted", async () => {
  const calls = stubFetch();
  let res = await feedback.fetch(post({ message: "hello" }, { Origin: "https://evil.test" }));
  assert.equal(res.status, 403);
  assert.equal(calls.length, 0);

  res = await feedback.fetch(post({ message: "hello" }, { Origin: "https://example.test" }));
  assert.equal(res.status, 201);
  assert.equal(calls.length, 1);

  res = await feedback.fetch(post({ message: "hello" }, { Origin: "not a url" }));
  assert.equal(res.status, 403);
});

test("api: honeypot succeeds without forwarding", async () => {
  const calls = stubFetch();
  const res = await feedback.fetch(post({ message: "hello", website: "http://spam.example" }));
  assert.equal(res.status, 201);
  assert.deepEqual(await res.json(), { ok: true });
  assert.equal(calls.length, 0);
});

test("api: missing env returns 503 and does not pretend success", async () => {
  const calls = stubFetch();
  delete process.env.FEEDBACK_SECRET;
  let res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 503);
  let body = await res.json();
  assert.equal(body.ok, false);
  assert.equal(calls.length, 0);

  process.env.FEEDBACK_SECRET = SECRET;
  delete process.env.FEEDBACK_SHEET_URL;
  res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 503);
  body = await res.json();
  assert.equal(body.ok, false);
  assert.equal(calls.length, 0);
});

test("api: method and content-type checks", async () => {
  const calls = stubFetch();
  let res = await feedback.fetch(new Request("https://example.test/api/feedback", { method: "GET" }));
  assert.equal(res.status, 405);
  assert.equal(res.headers.get("allow"), "POST");
  assert.equal(res.headers.get("cache-control"), "no-store");

  res = await feedback.fetch(new Request("https://example.test/api/feedback", {
    method: "POST",
    headers: { "Content-Type": "text/plain" },
    body: "hello"
  }));
  assert.equal(res.status, 415);
  assert.equal(calls.length, 0);
});

test("api: rate_limited maps to 429", async () => {
  stubFetch(() => new Response(JSON.stringify({ ok: false, code: "rate_limited" }), { status: 200 }));
  const res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 429);
  const body = await res.json();
  assert.equal(body.ok, false);
  assert.equal(res.headers.get("cache-control"), "no-store");
});

test("api: HTML response or failed fetch maps to 502 without leaking internals", async () => {
  stubFetch(() => new Response("<html>login</html>", { status: 200 }));
  let res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 502);
  let text = await res.text();
  assert.equal(text.includes(SECRET), false);
  assert.equal(text.includes(SHEET_URL), false);
  assert.equal(JSON.parse(text).ok, false);

  globalThis.fetch = async () => {
    throw new Error(`boom ${SECRET} ${SHEET_URL}`);
  };
  res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 502);
  text = await res.text();
  assert.equal(text.includes(SECRET), false);
  assert.equal(text.includes(SHEET_URL), false);
});

test("api: timeout aborts the request and returns 502", async () => {
  globalThis.setTimeout = (fn, ms) => {
    if (ms === 10000) {
      fn();
      return 0;
    }
    return ORIGINAL_SET_TIMEOUT(fn, ms);
  };
  globalThis.fetch = (url, init) => new Promise((_, reject) => {
    const abort = () => reject(new DOMException("The operation was aborted.", "AbortError"));
    if (init.signal.aborted) abort();
    else init.signal.addEventListener("abort", abort);
  });
  const res = await feedback.fetch(post({ message: "hello" }));
  assert.equal(res.status, 502);
});

test("api: sender is HMAC of first forwarded IP and secrets/IP never leak", async () => {
  const calls = stubFetch();
  const ip = "203.0.113.9";
  const res = await feedback.fetch(post(
    { message: "hello" },
    { "X-Forwarded-For": `${ip}, 10.0.0.2` }
  ));
  assert.equal(res.status, 201);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].body.sender, expectedSender(ip));
  assert.notEqual(calls[0].body.sender, ip);
  assert.equal(calls[0].init.redirect, "follow");
  const text = await res.text();
  assert.equal(text.includes(SECRET), false);
  assert.equal(text.includes(ip), false);
  assert.equal(text.includes(SHEET_URL), false);
});

test("api: control characters removed, newlines kept in message, fields trimmed", async () => {
  const calls = stubFetch();
  const res = await feedback.fetch(post({
    message: "  \u0000hello\r\nworld\u0007  ",
    name: "  A\u0007B  ",
    topic: "  T\u0009T  "
  }));
  assert.equal(res.status, 201);
  assert.equal(calls[0].body.message, "hello\nworld");
  assert.equal(calls[0].body.name, "AB");
  assert.equal(calls[0].body.topic, "TT");
});

test("api: 429 and 502 responses do not leak secret, URL or IP", async () => {
  const ip = "198.51.100.7";
  const headers = { "X-Forwarded-For": ip };

  stubFetch(() => new Response(JSON.stringify({ ok: false, code: "rate_limited" }), { status: 200 }));
  let text = await (await feedback.fetch(post({ message: "hello" }, headers))).text();
  assert.equal(text.includes(SECRET), false);
  assert.equal(text.includes(SHEET_URL), false);
  assert.equal(text.includes(ip), false);

  stubFetch(() => new Response("<html>bad</html>", { status: 200 }));
  text = await (await feedback.fetch(post({ message: "hello" }, headers))).text();
  assert.equal(text.includes(SECRET), false);
  assert.equal(text.includes(SHEET_URL), false);
  assert.equal(text.includes(ip), false);
});

// ---- Code.gs via vm with Google service mocks ----

const CODE_GS = readFileSync(fileURLToPath(new URL("./Code.gs", import.meta.url)), "utf8");

function makeHarness({ lockOk = true } = {}) {
  const clock = { now: Date.UTC(2026, 11, 23, 10, 0, 0) };
  class FakeDate extends Date {
    constructor(...args) {
      if (args.length === 0) super(clock.now);
      else super(...args);
    }
    static now() {
      return clock.now;
    }
  }

  const props = new Map([["FEEDBACK_SECRET", "sheet-secret"]]);
  const cacheStore = new Map();
  const sheets = new Map();
  const state = { lockTries: 0, lockReleased: 0, lockOk };

  function makeSheet(name) {
    return {
      name,
      rows: [],
      appendRow(row) {
        this.rows.push(row);
      },
      getLastRow() {
        return this.rows.length;
      }
    };
  }

  const sandbox = {
    Date: FakeDate,
    CacheService: {
      getScriptCache() {
        return {
          get(key) {
            const entry = cacheStore.get(key);
            if (!entry) return null;
            if (clock.now >= entry.expiresAt) {
              cacheStore.delete(key);
              return null;
            }
            return entry.value;
          },
          put(key, value, ttlSeconds) {
            cacheStore.set(key, { value: String(value), expiresAt: clock.now + ttlSeconds * 1000 });
          }
        };
      }
    },
    PropertiesService: {
      getScriptProperties() {
        return {
          getProperty(key) {
            return props.has(key) ? props.get(key) : null;
          },
          setProperty(key, value) {
            props.set(key, String(value));
          }
        };
      }
    },
    LockService: {
      getScriptLock() {
        return {
          tryLock() {
            state.lockTries++;
            return state.lockOk;
          },
          releaseLock() {
            state.lockReleased++;
          }
        };
      }
    },
    SpreadsheetApp: {
      getActiveSpreadsheet() {
        return {
          getSheetByName(name) {
            return sheets.get(name) || null;
          },
          insertSheet(name) {
            const sheet = makeSheet(name);
            sheets.set(name, sheet);
            return sheet;
          }
        };
      }
    },
    ContentService: {
      MimeType: { JSON: "application/json" },
      createTextOutput(text) {
        const out = { text, mime: "text/plain" };
        out.setMimeType = (mime) => {
          out.mime = mime;
          return out;
        };
        return out;
      }
    }
  };

  vm.createContext(sandbox);
  vm.runInContext(CODE_GS, sandbox, { filename: "Code.gs" });

  function call(payload) {
    const contents = typeof payload === "string" ? payload : JSON.stringify(payload);
    const out = sandbox.doPost({ postData: { contents } });
    return { out, json: JSON.parse(out.text) };
  }

  function rows() {
    const sheet = sheets.get("feedback");
    return sheet ? sheet.rows : [];
  }

  function dataRows() {
    return rows().slice(1);
  }

  return { sandbox, state, clock, props, sheets, call, rows, dataRows };
}

function sheetPayload(overrides = {}) {
  return {
    secret: "sheet-secret",
    sender: "sender-a",
    name: "",
    topic: "",
    message: "hello world",
    ...overrides
  };
}

test("code.gs: 3 requests pass, 4th is rate limited", () => {
  const h = makeHarness();
  for (let i = 0; i < 3; i++) {
    const { json, out } = h.call(sheetPayload());
    assert.deepEqual(json, { ok: true });
    assert.equal(out.mime, "application/json");
  }
  const fourth = h.call(sheetPayload());
  assert.deepEqual(fourth.json, { ok: false, code: "rate_limited" });
  assert.equal(h.dataRows().length, 3);
  assert.equal(h.state.lockReleased, 4);
});

test("code.gs: different sender is not affected by another sender", () => {
  const h = makeHarness();
  for (let i = 0; i < 3; i++) h.call(sheetPayload({ sender: "sender-a" }));
  assert.equal(h.call(sheetPayload({ sender: "sender-a" })).json.code, "rate_limited");

  const other = h.call(sheetPayload({ sender: "sender-b" }));
  assert.deepEqual(other.json, { ok: true });
  assert.equal(h.dataRows().length, 4);
});

test("code.gs: 10 minute window starts at first request, not sliding", () => {
  const h = makeHarness();
  const minute = 60 * 1000;
  assert.deepEqual(h.call(sheetPayload()).json, { ok: true });
  h.clock.now += 5 * minute;
  assert.deepEqual(h.call(sheetPayload()).json, { ok: true });
  h.clock.now += 4 * minute;
  assert.deepEqual(h.call(sheetPayload()).json, { ok: true });
  h.clock.now += 1 * minute;
  assert.deepEqual(h.call(sheetPayload()).json, { ok: true });
  assert.equal(h.dataRows().length, 4);
});

test("code.gs: daily limit 200 across all senders and resets on new day", () => {
  const h = makeHarness();
  for (let i = 0; i < 200; i++) {
    const res = h.call(sheetPayload({ sender: `sender-${i}` }));
    assert.deepEqual(res.json, { ok: true }, `request ${i}`);
  }
  const blocked = h.call(sheetPayload({ sender: "sender-extra" }));
  assert.deepEqual(blocked.json, { ok: false, code: "rate_limited" });
  assert.equal(h.dataRows().length, 200);

  const dailyKeys = Array.from(h.props.keys()).filter((key) => key !== "FEEDBACK_SECRET");
  assert.equal(dailyKeys.length, 1);
  assert.equal(JSON.parse(h.props.get(dailyKeys[0])).count, 200);

  h.clock.now += 24 * 60 * 60 * 1000;
  const nextDay = h.call(sheetPayload({ sender: "sender-next-day" }));
  assert.deepEqual(nextDay.json, { ok: true });
  assert.equal(JSON.parse(h.props.get(dailyKeys[0])).count, 1);
});

test("code.gs: secret wrong or property empty is unauthorized", () => {
  let h = makeHarness();
  assert.deepEqual(h.call(sheetPayload({ secret: "wrong" })).json, { ok: false, code: "unauthorized" });
  assert.deepEqual(h.call(sheetPayload({ secret: 123 })).json, { ok: false, code: "unauthorized" });
  assert.equal(h.sheets.has("feedback"), false);

  h = makeHarness();
  h.props.delete("FEEDBACK_SECRET");
  assert.deepEqual(h.call(sheetPayload({ secret: "sheet-secret" })).json, { ok: false, code: "unauthorized" });
  h.props.set("FEEDBACK_SECRET", "");
  assert.deepEqual(h.call(sheetPayload({ secret: "" })).json, { ok: false, code: "unauthorized" });
  assert.equal(h.sheets.has("feedback"), false);
});

test("code.gs: validation duplicates types and length limits", () => {
  const h = makeHarness();
  const cases = [
    "{bad json",
    null,
    [],
    sheetPayload({ message: "four" }),
    sheetPayload({ message: "a".repeat(1001) }),
    sheetPayload({ message: 123 }),
    sheetPayload({ name: 123 }),
    sheetPayload({ topic: 123 }),
    sheetPayload({ name: "n".repeat(41) }),
    sheetPayload({ topic: "t".repeat(81) }),
    sheetPayload({ sender: "" }),
    sheetPayload({ sender: 123 }),
    sheetPayload({ sender: "s".repeat(129) })
  ];
  for (const payload of cases) {
    const res = h.call(payload);
    assert.deepEqual(res.json, { ok: false, code: "invalid" }, JSON.stringify(payload));
  }
  assert.equal(h.sheets.has("feedback"), false);
});

test("code.gs: creates feedback sheet with headers, stores row without sender", () => {
  const h = makeHarness();
  const res = h.call(sheetPayload({
    sender: "sender-secret-value",
    name: "ชื่อทดสอบ",
    topic: "หัวข้อ",
    message: "ข้อความทดสอบ"
  }));
  assert.deepEqual(res.json, { ok: true });
  assert.deepEqual(Array.from(h.rows()[0]), ["เวลา", "ชื่อ", "หัวข้อ", "ข้อความ", "สถานะ"]);
  const row = h.dataRows()[0];
  assert.equal(row.length, 5);
  assert.equal(row[1], "ชื่อทดสอบ");
  assert.equal(row[2], "หัวข้อ");
  assert.equal(row[3], "ข้อความทดสอบ");
  assert.equal(row[4], "ใหม่");
  assert.equal(Array.from(row).includes("sender-secret-value"), false);

  h.call(sheetPayload({ sender: "sender-b" }));
  assert.equal(h.rows().length, 3);
  assert.deepEqual(Array.from(h.rows()[0]), ["เวลา", "ชื่อ", "หัวข้อ", "ข้อความ", "สถานะ"]);
});

test("code.gs: formula-like cells are stored as plain text", () => {
  const h = makeHarness();
  const messages = ["=SUM(A1)", "+12345", "-12345", "@12345", "\t=SUM(A1)", "\r=SUM(A1)"];
  messages.forEach((message, index) => {
    const res = h.call(sheetPayload({
      sender: `formula-${index}`,
      name: "=cmd",
      topic: "@topic",
      message
    }));
    assert.deepEqual(res.json, { ok: true });
    const row = h.dataRows()[index];
    assert.equal(row[1], "'=cmd");
    assert.equal(row[2], "'@topic");
    assert.ok(row[3].startsWith("'"), `cell should be text guarded: ${JSON.stringify(row[3])}`);
  });
});

test("code.gs: lock unavailable returns error without appending", () => {
  const h = makeHarness({ lockOk: false });
  const res = h.call(sheetPayload());
  assert.deepEqual(res.json, { ok: false, code: "error" });
  assert.equal(h.state.lockTries, 1);
  assert.equal(h.state.lockReleased, 0);
  assert.equal(h.sheets.has("feedback"), false);
});
