import { createHmac } from "node:crypto";

const MAX_BODY_BYTES = 8 * 1024;
const FETCH_TIMEOUT_MS = 10000;
const MIN_MESSAGE = 5;
const MAX_MESSAGE = 1000;
const MAX_NAME = 40;
const MAX_TOPIC = 80;
const CONTROL_KEEP_NEWLINE = /[\u0000-\u0009\u000B-\u001F\u007F-\u009F]/g;
const CONTROL_ALL = /[\u0000-\u001F\u007F-\u009F]/g;

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...headers
    }
  });
}

function invalid() {
  return json({ ok: false, error: "ข้อมูลไม่ถูกต้อง" }, 400);
}

async function readBody(request) {
  if (!request.body) return { text: "" };
  const reader = request.body.getReader();
  const decoder = new TextDecoder();
  let size = 0;
  let text = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > MAX_BODY_BYTES) {
      await reader.cancel().catch(() => {});
      return { tooLarge: true };
    }
    text += decoder.decode(value, { stream: true });
  }
  text += decoder.decode();
  return { text };
}

export default {
  async fetch(request) {
    if (request.method !== "POST") {
      return json({ ok: false, error: "ไม่รองรับวิธีนี้" }, 405, { Allow: "POST" });
    }

    const sheetUrl = process.env.FEEDBACK_SHEET_URL;
    const secret = process.env.FEEDBACK_SECRET;
    if (!sheetUrl || !secret) {
      return json({ ok: false, error: "ยังไม่พร้อมรับความคิดเห็น" }, 503);
    }

    const contentType = (request.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
    if (contentType !== "application/json") {
      return json({ ok: false, error: "ต้องส่งเป็น JSON" }, 415);
    }

    const origin = request.headers.get("origin");
    if (origin !== null) {
      let originHost = "";
      try {
        originHost = new URL(origin).host.toLowerCase();
      } catch (_err) {
        originHost = "";
      }
      const requestHost = (request.headers.get("host") || new URL(request.url).host).toLowerCase();
      if (!originHost || originHost !== requestHost) {
        return json({ ok: false, error: "ไม่อนุญาต" }, 403);
      }
    }

    const rawBody = await readBody(request);
    if (rawBody.tooLarge) {
      return json({ ok: false, error: "ข้อมูลใหญ่เกินไป" }, 413);
    }

    let body;
    try {
      body = JSON.parse(rawBody.text);
    } catch (_err) {
      return invalid();
    }
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return invalid();
    }

    if (body.website !== undefined && body.website !== null && String(body.website).trim() !== "") {
      return json({ ok: true }, 201);
    }

    if (typeof body.message !== "string") return invalid();
    if (body.name !== undefined && typeof body.name !== "string") return invalid();
    if (body.topic !== undefined && typeof body.topic !== "string") return invalid();

    const message = body.message.replace(CONTROL_KEEP_NEWLINE, "").trim();
    const name = (body.name || "").replace(CONTROL_ALL, "").trim();
    const topic = (body.topic || "").replace(CONTROL_ALL, "").trim();

    if (message.length < MIN_MESSAGE || message.length > MAX_MESSAGE) return invalid();
    if (name.length > MAX_NAME) return invalid();
    if (topic.length > MAX_TOPIC) return invalid();

    const ip = (request.headers.get("x-forwarded-for") || "").split(",")[0].trim();
    const sender = createHmac("sha256", secret).update(ip).digest("hex");

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
    let data;
    try {
      const response = await fetch(sheetUrl, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ secret, sender, name, topic, message }),
        redirect: "follow",
        signal: controller.signal
      });
      if (!response.ok) {
        return json({ ok: false, error: "ส่งความคิดเห็นไม่สำเร็จ" }, 502);
      }
      data = JSON.parse(await response.text());
    } catch (_err) {
      return json({ ok: false, error: "ส่งความคิดเห็นไม่สำเร็จ" }, 502);
    } finally {
      clearTimeout(timer);
    }

    if (data && data.ok === true) {
      return json({ ok: true }, 201);
    }
    if (data && data.ok === false && data.code === "rate_limited") {
      return json({ ok: false, error: "ส่งบ่อยเกินไป กรุณารอประมาณ 10 นาที" }, 429);
    }
    return json({ ok: false, error: "ส่งความคิดเห็นไม่สำเร็จ" }, 502);
  }
};
