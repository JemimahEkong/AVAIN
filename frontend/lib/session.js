"use client";

import { useEffect, useState } from "react";

const KEY = "avain.session.v1";
const LIMIT = 40;

/** Transactions this browser actually sent. Never presented as chain history. */
export function readSession() {
  if (typeof window === "undefined") return [];
  try {
    const raw = window.localStorage.getItem(KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function addSessionEntry(entry) {
  if (typeof window === "undefined") return;
  try {
    const next = [{ ...entry, at: Date.now() }, ...readSession()].slice(0, LIMIT);
    window.localStorage.setItem(KEY, JSON.stringify(next));
    window.dispatchEvent(new Event("avain:session"));
  } catch {
    /* storage unavailable — the tx hash is still shown by the component */
  }
}

export function useSessionJournal() {
  const [entries, setEntries] = useState([]);

  useEffect(() => {
    const sync = () => setEntries(readSession());
    sync();
    window.addEventListener("avain:session", sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener("avain:session", sync);
      window.removeEventListener("storage", sync);
    };
  }, []);

  return entries;
}
