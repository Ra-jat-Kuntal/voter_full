import { config } from '../config.js';

/** Today's date (YYYY-MM-DD) in the app time zone (IST by default). */
export function today(tz = config.timezone): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
}

/** month*100+day for each of the next `days` days starting today (handles year wrap). */
export function upcomingMonthDays(days: number, from = today()): number[] {
  const [y, m, d] = from.split('-').map(Number);
  const out: number[] = [];
  for (let i = 0; i < days; i++) {
    const dt = new Date(Date.UTC(y, m - 1, d + i));
    out.push((dt.getUTCMonth() + 1) * 100 + dt.getUTCDate());
  }
  // Feb 29 birthdays show on Feb 28 in non-leap years.
  if (out.includes(228) && !out.includes(229)) {
    const leap = (yr: number) => (yr % 4 === 0 && yr % 100 !== 0) || yr % 400 === 0;
    if (!leap(y)) out.push(229);
  }
  return out;
}

/** Accepts 2024-01-31, 31-01-2024, 31/01/2024, 31.01.2024 or a Date. Returns YYYY-MM-DD or null. */
export function parseLooseDate(v: unknown): string | null {
  if (v === null || v === undefined || v === '') return null;
  if (v instanceof Date && !isNaN(v.getTime())) return v.toISOString().slice(0, 10);
  const s = String(v).trim();
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
  let y: number, mo: number, d: number;
  if (m) [y, mo, d] = [+m[1], +m[2], +m[3]];
  else if ((m = s.match(/^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$/))) [d, mo, y] = [+m[1], +m[2], +m[3]];
  else return null;
  const dt = new Date(Date.UTC(y, mo - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== mo - 1 || dt.getUTCDate() !== d) return null;
  return dt.toISOString().slice(0, 10);
}
