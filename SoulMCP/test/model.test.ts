import { describe, expect, it } from "vitest";
import { addDays, isDate, today, weekday } from "../src/dates";
import { decode, encode } from "../src/firebase";
import { newID, occurrences, type Task, toTask } from "../src/model";

const event = (o: Partial<Task>) => toTask({ id: "x", title: "T", date: "2026-12-28", time: "10:00", kind: "event", ...o });

describe("Datum", () => {
  it("rechnet wie die App", () => {
    expect(weekday("2026-12-28")).toBe(0); // Montag
    expect(weekday("2027-01-03")).toBe(6);
    expect(addDays("2026-12-31", 1)).toBe("2027-01-01");
    expect(isDate("2026-02-30")).toBe(false);
    expect(isDate("2028-02-29")).toBe(true);
  });
  it("nimmt für „heute“ die Zeitzone von Niklas", () => {
    expect(today("Asia/Seoul", new Date("2026-12-28T16:00:00Z"))).toBe("2026-12-29");
    expect(today("Europe/Berlin", new Date("2026-12-28T16:00:00Z"))).toBe("2026-12-28");
  });
});

describe("Wiederholungen", () => {
  it("löst Terminserien auf, mit skip und repeatUntil", () => {
    const t = event({ repeat: "daily", skip: ["2026-12-30"], repeatUntil: "2027-01-01" });
    expect(occurrences(t, "2026-12-29", "2027-01-05")).toEqual(["2026-12-29", "2026-12-31", "2027-01-01"]);
  });
  it("kann Werktage, eigene Tage, wöchentlich und monatlich", () => {
    const days = (repeat: string) => occurrences(event({ repeat }), "2026-12-28", "2027-01-31");
    expect(days("weekdays")).not.toContain("2027-01-02");
    expect(days("days:0,2").slice(0, 3)).toEqual(["2026-12-28", "2026-12-30", "2027-01-04"]);
    expect(days("weekly")).toHaveLength(5);
    expect(days("monthly")).toEqual(["2026-12-28", "2027-01-28"]);
  });
  it("lässt Aufgaben nicht von selbst weiterlaufen", () => {
    expect(occurrences(event({ kind: "", repeat: "daily" }), "2026-12-28", "2027-01-05")).toEqual(["2026-12-28"]);
  });
});

it("übersetzt Firestore-Werte hin und zurück", () => {
  const v = { a: "x", b: 1, c: 1.5, d: true, e: null, f: ["y", 2], g: { h: 1766980000000 } };
  expect(decode(encode(v))).toEqual(v);
});

it("erzeugt IDs im Format der App", () => {
  expect(newID(1766980000000)).toMatch(/^[0-9a-z]{14}$/);
});
