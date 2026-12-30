// model.ts – Datenmodell von Soul. Gleiche Felder und Regeln wie Soul/TaskItem.swift, TaskStore.add() und addProject().

import { addDays, weekday } from "./dates";

export type Doc = Record<string, unknown> & { id: string };

export interface Task {
  id: string;
  title: string;
  notes: string;
  date: string | null;
  time: string | null;
  duration: number;
  status: string;
  repeat: string;
  repeatUntil: string | null;
  skip: string[];
  projectId: string | null;
  kind: string;
}

export interface Project {
  id: string;
  name: string;
  goal: string;
  notes: string;
  archived: boolean;
  createdAt: number;
}

const str = (v: unknown) => (typeof v === "string" ? v : null);

export function toTask(d: Doc): Task {
  return {
    id: d.id,
    title: str(d.title) ?? "(ohne Titel)",
    notes: str(d.notes) ?? "",
    date: str(d.date),
    time: str(d.time),
    duration: typeof d.duration === "number" ? d.duration : 60,
    status: str(d.status) ?? "todo",
    repeat: str(d.repeat) ?? "",
    repeatUntil: str(d.repeatUntil),
    skip: Array.isArray(d.skip) ? d.skip.filter((x) => typeof x === "string") : [],
    projectId: str(d.projectId),
    kind: str(d.kind) ?? "",
  };
}

export function toProject(d: Doc): Project {
  return {
    id: d.id,
    name: str(d.name) ?? "Projekt",
    goal: str(d.goal) ?? "",
    notes: str(d.notes) ?? "",
    archived: d.archived === true,
    createdAt: typeof d.createdAt === "number" ? d.createdAt : 0,
  };
}

/** Termin statt Aufgabe. Ohne Tag oder Uhrzeit zählt der Eintrag wieder als Aufgabe. */
export const isEvent = (t: Task) => t.kind === "event" && t.date !== null && t.time !== null;

/** Fällt eine offene Wiederholung an diesem Tag an? Nur Tage NACH ihrem Datum. */
export function repeatsOn(t: Task, day: string): boolean {
  if (!t.repeat || !t.date || t.status === "done" || day <= t.date || t.skip.includes(day)) return false;
  if (t.repeatUntil && day > t.repeatUntil) return false;
  if (t.repeat.startsWith("days:")) return t.repeat.slice(5).split(",").includes(String(weekday(day)));
  switch (t.repeat) {
    case "daily": return true;
    case "weekdays": return weekday(day) < 5;
    case "weekly": return weekday(day) === weekday(t.date);
    case "monthly": return day.slice(-2) === t.date.slice(-2);
    default: return false;
  }
}

/** Alle Tage von from bis to (inklusive), an denen der Eintrag stattfindet. Nur Termine laufen als Serie weiter. */
export function occurrences(t: Task, from: string, to: string): string[] {
  if (!t.date) return [];
  const out = t.date >= from && t.date <= to ? [t.date] : [];
  if (!isEvent(t) || !t.repeat) return out;
  let d = addDays(t.date, 1);
  if (d < from) d = from;
  for (; d <= to; d = addDays(d, 1)) if (repeatsOn(t, d)) out.push(d);
  return out;
}

/** Gleiche ID-Art wie newID() in der App: Zeit (Basis 36) + 6 Zufallszeichen */
export function newID(now = Date.now()): string {
  const chars = "abcdefghijklmnopqrstuvwxyz0123456789";
  const rnd = crypto.getRandomValues(new Uint32Array(6));
  return now.toString(36) + Array.from(rnd, (n) => chars[n % chars.length]).join("");
}

export interface NewTask {
  title: string;
  notes?: string;
  date?: string | null;
  time?: string | null;
  duration?: number;
  repeat?: string;
  remind?: number | null;
  projectId?: string | null;
  kind: "" | "event";
}

export function taskDoc(t: NewTask, now = Date.now()): Doc {
  return {
    id: newID(now), title: t.title, notes: t.notes ?? "", projectId: t.projectId ?? null,
    date: t.date ?? null, time: t.date ? (t.time ?? null) : null,
    duration: t.duration ?? 60, priority: "", status: "todo", repeat: t.repeat ?? "",
    remind: t.remind ?? null, doneAt: null, ai: false, kind: t.kind,
    createdAt: now, updatedAt: now,
  };
}

export const PROJECT_COLORS = ["#e5484d", "#f76b15", "#e2a336", "#30a46c", "#12a594", "#0090ff", "#6e56cf", "#d6409f", "#8d8d86"];

export function projectDoc(p: { name: string; goal?: string; color: string }, now = Date.now()): Doc {
  return {
    id: newID(now), name: p.name, color: p.color, icon: null, goal: p.goal ?? "", notes: "",
    archived: false, createdAt: now, updatedAt: now,
  };
}
