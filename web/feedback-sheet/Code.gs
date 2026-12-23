const SECRET_PROPERTY = "FEEDBACK_SECRET";
const DAILY_STATE_PROPERTY = "FEEDBACK_DAILY_STATE";
const SHEET_NAME = "feedback";
const SENDER_LIMIT = 3;
const SENDER_WINDOW_MS = 10 * 60 * 1000;
const DAILY_LIMIT = 200;
const MIN_MESSAGE_LENGTH = 5;
const MAX_MESSAGE_LENGTH = 1000;
const MAX_NAME_LENGTH = 40;
const MAX_TOPIC_LENGTH = 80;
const MAX_SENDER_LENGTH = 128;
const LOCK_TIMEOUT_MS = 10000;
const SHEET_HEADERS = ["เวลา", "ชื่อ", "หัวข้อ", "ข้อความ", "สถานะ"];

function doPost(e) {
  try {
    return handlePost(e);
  } catch (_err) {
    return respond({ ok: false, code: "error" });
  }
}

function handlePost(e) {
  let body;
  try {
    body = JSON.parse(e && e.postData && e.postData.contents ? e.postData.contents : "");
  } catch (_err) {
    return respond({ ok: false, code: "invalid" });
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return respond({ ok: false, code: "invalid" });
  }

  const props = PropertiesService.getScriptProperties();
  const expectedSecret = props.getProperty(SECRET_PROPERTY);
  if (!expectedSecret || typeof expectedSecret !== "string" || typeof body.secret !== "string" || body.secret !== expectedSecret) {
    return respond({ ok: false, code: "unauthorized" });
  }

  if (typeof body.sender !== "string" || body.sender.length < 1 || body.sender.length > MAX_SENDER_LENGTH) {
    return respond({ ok: false, code: "invalid" });
  }
  if (typeof body.message !== "string") {
    return respond({ ok: false, code: "invalid" });
  }
  if (body.name !== undefined && typeof body.name !== "string") {
    return respond({ ok: false, code: "invalid" });
  }
  if (body.topic !== undefined && typeof body.topic !== "string") {
    return respond({ ok: false, code: "invalid" });
  }

  const message = stripControl(body.message, true).trim();
  const name = stripControl(body.name || "", false).trim();
  const topic = stripControl(body.topic || "", false).trim();

  if (message.length < MIN_MESSAGE_LENGTH || message.length > MAX_MESSAGE_LENGTH) {
    return respond({ ok: false, code: "invalid" });
  }
  if (name.length > MAX_NAME_LENGTH || topic.length > MAX_TOPIC_LENGTH) {
    return respond({ ok: false, code: "invalid" });
  }

  const lock = LockService.getScriptLock();
  if (!lock.tryLock(LOCK_TIMEOUT_MS)) {
    return respond({ ok: false, code: "error" });
  }
  try {
    const now = Date.now();
    const senderState = readSender(body.sender, now);
    if (senderState.count >= SENDER_LIMIT) {
      return respond({ ok: false, code: "rate_limited" });
    }
    const daily = readDaily(now);
    if (daily.count >= DAILY_LIMIT) {
      return respond({ ok: false, code: "rate_limited" });
    }

    appendFeedback(name, topic, message);

    writeSender(senderState, now);
    writeDaily(daily.date, daily.count + 1);
    return respond({ ok: true });
  } finally {
    lock.releaseLock();
  }
}

function stripControl(value, keepNewlines) {
  return keepNewlines
    ? value.replace(/[\u0000-\u0009\u000B-\u001F\u007F-\u009F]/g, "")
    : value.replace(/[\u0000-\u001F\u007F-\u009F]/g, "");
}

function readSender(sender, now) {
  const key = "feedback_rl_" + sender;
  const raw = CacheService.getScriptCache().get(key);
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (
        parsed &&
        typeof parsed.start === "number" &&
        typeof parsed.count === "number" &&
        parsed.start <= now &&
        now - parsed.start < SENDER_WINDOW_MS
      ) {
        return { key: key, start: parsed.start, count: parsed.count };
      }
    } catch (_err) {
      // corrupt cache value falls through to a fresh window
    }
  }
  return { key: key, start: now, count: 0 };
}

function writeSender(state, now) {
  const remainingMs = state.start + SENDER_WINDOW_MS - now;
  const ttlSeconds = Math.max(1, Math.ceil(remainingMs / 1000));
  CacheService.getScriptCache().put(
    state.key,
    JSON.stringify({ start: state.start, count: state.count + 1 }),
    ttlSeconds
  );
}

function todayKey(now) {
  return new Date(now).toISOString().slice(0, 10);
}

function readDaily(now) {
  const date = todayKey(now);
  const raw = PropertiesService.getScriptProperties().getProperty(DAILY_STATE_PROPERTY);
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (parsed && parsed.date === date && typeof parsed.count === "number" && parsed.count >= 0) {
        return { date: date, count: Math.floor(parsed.count) };
      }
    } catch (_err) {
      // corrupt daily state starts a new count
    }
  }
  return { date: date, count: 0 };
}

function writeDaily(date, count) {
  PropertiesService.getScriptProperties().setProperty(
    DAILY_STATE_PROPERTY,
    JSON.stringify({ date: date, count: count })
  );
}

function safeCell(value) {
  const text = String(value);
  return /^[=+\-@\t\r]/.test(text) ? "'" + text : text;
}

function appendFeedback(name, topic, message) {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  let sheet = ss.getSheetByName(SHEET_NAME);
  if (!sheet) {
    sheet = ss.insertSheet(SHEET_NAME);
    sheet.appendRow(SHEET_HEADERS);
  } else if (sheet.getLastRow() === 0) {
    sheet.appendRow(SHEET_HEADERS);
  }
  sheet.appendRow([new Date(), safeCell(name), safeCell(topic), safeCell(message), "ใหม่"]);
}

function respond(payload) {
  return ContentService.createTextOutput(JSON.stringify(payload)).setMimeType(ContentService.MimeType.JSON);
}
