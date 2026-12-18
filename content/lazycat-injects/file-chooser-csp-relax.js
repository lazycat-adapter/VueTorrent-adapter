const __lzcChooserCspRelax = true;
const cspHeader =
  ctx.headers.get("Content-Security-Policy") ||
  ctx.headers.get("content-security-policy");
if (!cspHeader) {
  return;
}

const requestHost = String(ctx.request?.host || "")
  .split(":")[0]
  .toLowerCase();
const firstDot = requestHost.indexOf(".");
if (
  firstDot <= 0 ||
  !/^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.){2,}heiyu\.space$/.test(requestHost)
) {
  return;
}

const fileOrigin = "https://file." + requestHost.slice(firstDot + 1);
const rawDirectives = String(cspHeader)
  .split(";")
  .map((part) => part.trim())
  .filter(Boolean);
if (rawDirectives.length === 0) {
  return;
}

const appendSource = (tokens, origin) => {
  const lowerTokens = tokens.map((t) => t.toLowerCase());
  if (lowerTokens.includes("*") || lowerTokens.includes(origin)) {
    return { tokens, changed: false };
  }
  const next = tokens.filter((t) => t.toLowerCase() !== "'none'");
  next.push(origin);
  return { tokens: next, changed: true };
};

let hasFrameSrc = false;
let hasChildSrc = false;
let defaultSrcTokens = null;
let changed = false;

const nextDirectives = rawDirectives.map((dir) => {
  const parts = dir.split(/\s+/).filter(Boolean);
  const name = (parts[0] || "").toLowerCase();
  const vals = parts.slice(1);
  if (name === "frame-src") {
    hasFrameSrc = true;
    const res = appendSource(vals, fileOrigin);
    if (res.changed) {
      changed = true;
      return "frame-src " + res.tokens.join(" ");
    }
    return dir;
  }
  if (name === "child-src") {
    hasChildSrc = true;
    const res = appendSource(vals, fileOrigin);
    if (res.changed) {
      changed = true;
      return "child-src " + res.tokens.join(" ");
    }
    return dir;
  }
  if (name === "default-src") {
    defaultSrcTokens = vals;
  }
  return dir;
});

if (!hasFrameSrc && !hasChildSrc && defaultSrcTokens !== null) {
  const res = appendSource(defaultSrcTokens, fileOrigin);
  if (res.changed) {
    nextDirectives.push("frame-src " + res.tokens.join(" "));
    changed = true;
  }
}

if (changed) {
  ctx.headers.set("Content-Security-Policy", nextDirectives.join("; "));
}
