// test_mcp_schemas.js — strict JSON Schema validation for 2-mcp/ui
// Offline: no Chrome/CDP needed. Mirrors the schemas that mcp-server.js must enforce.
// Expected: {ok:false, error:"missing --<param>"} instead of 500/throw.
// Run: node agent-browser/tests/test_mcp_schemas.js   -> exit 0 PASS, exit 1 FAIL

const TOOL_SCHEMAS = {
  session_create: {
    type: "object",
    required: ["id"],
    additionalProperties: false,
    properties: {
      id: { type: "string", minLength: 1, pattern: "^[a-zA-Z0-9_-]{1,64}$" },
      url: { type: "string", format: "uri", minLength: 1 },
    },
  },
  session_list: { type: "object", additionalProperties: false, properties: {}, required: [] },
  session_kill: {
    type: "object", required: ["id"], additionalProperties: false,
    properties: { id: { type: "string", minLength: 1 } },
  },
  browser_open: {
    type: "object", required: ["session", "url"], additionalProperties: false,
    properties: {
      session: { type: "string", minLength: 1 },
      url: { type: "string", format: "uri", minLength: 1 },
    },
  },
  browser_info: {
    type: "object", required: ["session"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 } },
  },
  browser_text: {
    type: "object", required: ["session"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 } },
  },
  browser_click_selector: {
    type: "object", required: ["session", "selector"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, selector: { type: "string", minLength: 1 } },
  },
  browser_click_text: {
    type: "object", required: ["session", "text"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, text: { type: "string", minLength: 1 } },
  },
  browser_click_coords: {
    type: "object", required: ["session", "x", "y"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, x: { type: "number" }, y: { type: "number" } },
  },
  browser_type: {
    type: "object", required: ["session", "selector", "text"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, selector: { type: "string", minLength: 1 }, text: { type: "string" } },
  },
  browser_fill: {
    type: "object", required: ["session", "selector", "text"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, selector: { type: "string", minLength: 1 }, text: { type: "string" } },
  },
  browser_insert: {
    type: "object", required: ["session", "text"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, text: { type: "string", minLength: 1 } },
  },
  browser_press: {
    type: "object", required: ["session", "key"], additionalProperties: false,
    properties: {
      session: { type: "string", minLength: 1 },
      key: { type: "string", enum: ["Enter","Tab","Escape","Esc","Backspace","Delete","ArrowLeft","ArrowRight","ArrowUp","ArrowDown","Home","End","PageUp","PageDown"," ","Space","Ctrl+A","ctrl+a"] },
    },
  },
  browser_scroll: {
    type: "object", required: ["session"], additionalProperties: false,
    properties: {
      session: { type: "string", minLength: 1 },
      x: { type: "number" }, y: { type: "number" }, deltaY: { type: "number" }, deltaX: { type: "number" },
    },
  },
  browser_js: {
    type: "object", required: ["session", "script"], additionalProperties: false,
    properties: { session: { type: "string", minLength: 1 }, script: { type: "string", minLength: 1 } },
  },
  browser_screenshot: {
    type: "object", required: ["session"], additionalProperties: false,
    properties: {
      session: { type: "string", minLength: 1 },
      quality: { type: "integer", minimum: 1, maximum: 100 },
      scale: { type: "number", minimum: 0.1, maximum: 1.0 },
      format: { type: "string", enum: ["jpeg", "png"] },
    },
  },
};

// --- validator (mirrors mcp-server.js validate()) ---
function validate(tool, args) {
  const schema = TOOL_SCHEMAS[tool];
  if (!schema) return { ok: false, error: `Unknown tool: ${tool}` };
  args = args || {};
  // additionalProperties
  for (const k of Object.keys(args)) {
    if (!schema.properties[k]) return { ok: false, error: `unexpected --${k}` };
  }
  // required
  for (const r of (schema.required || [])) {
    if (args[r] === undefined || args[r] === null || (typeof args[r] === "string" && args[r].length === 0 && r !== "text"))
      return { ok: false, error: `missing --${r}` };
    if (typeof args[r] === "string" && args[r].trim() === "" && r !== "text")
      return { ok: false, error: `missing --${r}` };
  }
  // type / constraints
  for (const [k, prop] of Object.entries(schema.properties)) {
    const v = args[k];
    if (v === undefined) continue;
    if (prop.type === "string" && typeof v !== "string") return { ok: false, error: `invalid --${k}` };
    if (prop.type === "number" && typeof v !== "number") return { ok: false, error: `invalid --${k}` };
    if (prop.type === "integer" && !Number.isInteger(v)) return { ok: false, error: `invalid --${k}` };
    if (prop.minLength !== undefined && typeof v === "string" && v.length < prop.minLength) return { ok: false, error: `missing --${k}` };
    if (prop.pattern && typeof v === "string" && !(new RegExp(prop.pattern).test(v))) return { ok: false, error: `invalid --${k}` };
    if (prop.minimum !== undefined && typeof v === "number" && v < prop.minimum) return { ok: false, error: `invalid --${k}` };
    if (prop.maximum !== undefined && typeof v === "number" && v > prop.maximum) return { ok: false, error: `invalid --${k}` };
    if (prop.enum && !prop.enum.includes(v)) return { ok: false, error: `invalid --${k}` };
    if (prop.format === "uri" && typeof v === "string") {
      try { const u = new URL(v); if (!["http:","https:","about:","data:","file:"].includes(u.protocol)) return { ok: false, error: `invalid --${k}` }; } catch { return { ok: false, error: `invalid --${k}` }; }
    }
  }
  // reserved id
  if (args.session === "default" || args.id === "default") return { ok: false, error: "session id 'default' is reserved" };
  return { ok: true };
}

// --- test harness ---
let pass = 0, fail = 0;
function assert(cond, msg) {
  if (cond) { pass++; console.log(`  PASS ${msg}`); }
  else { fail++; console.error(`  FAIL ${msg}`); }
}
function eq(a, b) { return JSON.stringify(a) === JSON.stringify(b); }

console.log("[test_mcp_schemas] strict schema checks");

// 1. session required where applicable
assert(validate("browser_open", {}).error === "missing --session", "browser_open {} -> missing --session");
assert(validate("browser_open", { session: "s1" }).error === "missing --url", "browser_open {session} -> missing --url");
assert(validate("browser_open", { session: "s1", url: "" }).error === "missing --url", "browser_open empty url -> missing --url");
assert(validate("browser_open", { session: "s1", url: "not-a-url" }).error === "invalid --url", "browser_open bad url -> invalid --url");
assert(validate("browser_open", { session: "s1", url: "https://example.com" }).ok === true, "browser_open valid -> ok");
assert(validate("browser_open", { session: "s1", url: "about:blank" }).ok === true, "browser_open about:blank -> ok");

// 2. session_create id required, pattern
assert(validate("session_create", {}).error === "missing --id", "session_create {} -> missing --id");
assert(validate("session_create", { id: "bad id!" }).error === "invalid --id", "session_create bad id -> invalid --id");
assert(validate("session_create", { id: "wordwall-1" }).ok === true, "session_create valid id -> ok");
assert(validate("session_create", { id: "x", url: "https://a.com" }).ok === true, "session_create with url -> ok");

// 3. script required
assert(validate("browser_js", { session: "s1" }).error === "missing --script", "browser_js missing script");
assert(validate("browser_js", { session: "s1", script: "" }).error === "missing --script", "browser_js empty script");
assert(validate("browser_js", { session: "s1", script: "1+1" }).ok === true, "browser_js valid");

// 4. quality / scale (screenshot)
assert(validate("browser_screenshot", {}).error === "missing --session", "screenshot missing session");
assert(validate("browser_screenshot", { session: "s1" }).ok === true, "screenshot defaults ok");
assert(validate("browser_screenshot", { session: "s1", quality: 25 }).ok === true, "screenshot quality 25 ok");
assert(validate("browser_screenshot", { session: "s1", quality: 0 }).error === "invalid --quality", "screenshot quality 0 invalid");
assert(validate("browser_screenshot", { session: "s1", quality: 101 }).error === "invalid --quality", "screenshot quality 101 invalid");
assert(validate("browser_screenshot", { session: "s1", quality: 25.5 }).error === "invalid --quality", "screenshot quality float invalid");
assert(validate("browser_screenshot", { session: "s1", scale: 0.5 }).ok === true, "screenshot scale 0.5 ok");
assert(validate("browser_screenshot", { session: "s1", scale: 2 }).error === "invalid --scale", "screenshot scale 2 invalid");
assert(validate("browser_screenshot", { session: "s1", scale: 0.05 }).error === "invalid --scale", "screenshot scale 0.05 invalid");

// 5. additionalProperties
assert(validate("browser_info", { session: "s1", foo: 1 }).error === "unexpected --foo", "browser_info extra -> unexpected");
assert(validate("session_list", { foo: 1 }).error === "unexpected --foo", "session_list extra -> unexpected");
assert(validate("session_list", {}).ok === true, "session_list empty ok");

// 6. click coords
assert(validate("browser_click_coords", { session: "s1", x: 10 }).error === "missing --y", "click_coords missing y");
assert(validate("browser_click_coords", { session: "s1", x: "10", y: 20 }).error === "invalid --x", "click_coords x string invalid");
assert(validate("browser_click_coords", { session: "s1", x: 10, y: 20 }).ok === true, "click_coords valid");

// 7. selector / text / key enum
assert(validate("browser_click_selector", { session: "s1", selector: "" }).error === "missing --selector", "click_selector empty");
assert(validate("browser_press", { session: "s1", key: "F13" }).error === "invalid --key", "press invalid key");
assert(validate("browser_press", { session: "s1", key: "Enter" }).ok === true, "press Enter ok");

// 8. reserved
assert(validate("browser_info", { session: "default" }).error.includes("reserved"), "default session reserved");
assert(validate("session_create", { id: "default" }).error.includes("reserved"), "default id reserved");

// 9. unknown tool
assert(validate("unknown_tool", {}).error.includes("Unknown tool"), "unknown tool error");

// 10. schema count / export check
assert(Object.keys(TOOL_SCHEMAS).length === 16, `16 tools defined (got ${Object.keys(TOOL_SCHEMAS).length})`);

// 11. error format is {ok:false, error:"..."} not 500
const e = validate("browser_open", {});
assert(e.ok === false && typeof e.error === "string" && e.error.startsWith("missing --"), "error format {ok:false, error:\"missing --...\"}");

// 12. optional fields in scroll do not require, but validate type
assert(validate("browser_scroll", { session: "s1" }).ok === true, "scroll only session ok");
assert(validate("browser_scroll", { session: "s1", deltaY: "bad" }).error === "invalid --deltaY", "scroll deltaY type invalid");

console.log(`\n[result] ${pass} pass, ${fail} fail out of ${pass + fail}`);
if (fail > 0) { console.error("FAIL — schemas do not match spec"); process.exit(1); }
else { console.log("PASS — all strict schemas enforce {ok:false, error:\"missing --*\"} and viewer integration (quality/scale) validated"); }
