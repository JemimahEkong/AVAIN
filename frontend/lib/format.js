export function shortAddress(address, size = 4) {
  if (!address) return "";
  return `${address.slice(0, 2 + size)}…${address.slice(-size)}`;
}

export function shortHash(hash) {
  if (!hash) return "";
  return `${hash.slice(0, 10)}…${hash.slice(-6)}`;
}

export function isAddress(value) {
  return typeof value === "string" && /^0x[a-fA-F0-9]{40}$/.test(value.trim());
}

/** bytes32 scheme ids are shown as their readable ASCII when they are printable. */
export function bytes32ToText(value) {
  if (!value || value === "0x") return "";
  try {
    const hex = value.slice(2);
    let out = "";
    for (let i = 0; i < hex.length; i += 2) {
      const code = parseInt(hex.slice(i, i + 2), 16);
      if (code === 0) break;
      if (code < 32 || code > 126) return value;
      out += String.fromCharCode(code);
    }
    return out || value;
  } catch {
    return value;
  }
}

export function formatTimestamp(seconds) {
  const n = Number(seconds);
  if (!n) return "—";
  const date = new Date(n * 1000);
  return date.toLocaleString(undefined, {
    year: "numeric",
    month: "short",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  });
}

export function relativeTime(seconds) {
  const n = Number(seconds);
  if (!n) return "—";
  const diff = Math.floor(Date.now() / 1000) - n;
  if (diff < 60) return "just now";
  if (diff < 3600) return `${Math.floor(diff / 60)}m ago`;
  if (diff < 86400) return `${Math.floor(diff / 3600)}h ago`;
  if (diff < 2592000) return `${Math.floor(diff / 86400)}d ago`;
  return formatTimestamp(n);
}

export function formatBytes1(value) {
  const n = typeof value === "string" ? parseInt(value, 16) : Number(value);
  return `0x${(n & 0xff).toString(16).padStart(2, "0")}`;
}

export function inputsToBits(inputs) {
  const n = typeof inputs === "string" ? parseInt(inputs, 16) : Number(inputs || 0);
  return [0, 1, 2, 3, 4, 5].map((i) => ((n >> i) & 1) === 1);
}

export function bitsToHex(bits) {
  return `0x${bits.reduce((acc, bit, i) => acc | (bit ? 1 << i : 0), 0)
    .toString(16)
    .padStart(2, "0")}`;
}
