// Calendario delle verifiche in formato iCalendar (.ics), da aggiungere in
// abbonamento al Calendario di Apple o a Google Calendar.
// Indirizzo: https://<progetto>.supabase.co/functions/v1/calendario-verifiche?t=<codice>
// Il codice segreto personale (t) riconosce l'utente: la funzione SQL
// public.calendario_eventi restituisce solo le verifiche dei suoi cantieri.
// Pubblicata senza verifica del JWT: i calendari non possono inviare
// intestazioni di autorizzazione, l'accesso e' protetto dal codice.
import { createClient } from "npm:@supabase/supabase-js@2";

const TZ = `BEGIN:VTIMEZONE
TZID:Europe/Rome
BEGIN:DAYLIGHT
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
TZNAME:CEST
DTSTART:19700329T020000
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
BEGIN:STANDARD
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
TZNAME:CET
DTSTART:19701025T030000
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
END:VTIMEZONE`;

// testo iCalendar: \ ; , e a capo vanno protetti
const testo = (s: unknown) =>
  String(s ?? "").replace(/\\/g, "\\\\").replace(/;/g, "\\;").replace(/,/g, "\\,").replace(/\r?\n/g, "\\n");

// righe al massimo di 75 byte, le successive iniziano con uno spazio
function piega(riga: string): string {
  const enc = new TextEncoder();
  if (enc.encode(riga).length <= 75) return riga;
  const out: string[] = [];
  let cur = "";
  for (const ch of riga) {
    if (enc.encode(cur + ch).length > (out.length ? 74 : 75)) { out.push(cur); cur = ""; }
    cur += ch;
  }
  out.push(cur);
  return out.join("\r\n ");
}

const ymd = (d: string) => d.replace(/-/g, "");
function giornoDopo(d: string): string {
  const x = new Date(d + "T12:00:00Z");
  x.setUTCDate(x.getUTCDate() + 1);
  return x.toISOString().slice(0, 10).replace(/-/g, "");
}

Deno.serve(async (req: Request) => {
  const t = new URL(req.url).searchParams.get("t") ?? "";
  if (!/^[A-Za-z0-9_-]{32,128}$/.test(t)) {
    return new Response("Indirizzo del calendario non valido", { status: 400 });
  }
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    auth: { persistSession: false },
  });
  const { data, error } = await sb.rpc("calendario_eventi", { p_token: t });
  if (error) return new Response("Errore: " + error.message, { status: 500 });

  const ora = new Date().toISOString().replace(/[-:]/g, "").replace(/\.\d+Z$/, "Z");
  const righe: string[] = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Studio SCS//Gestione cantieri//IT",
    "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH",
    "X-WR-CALNAME:Verifiche cantieri",
    "X-WR-CALDESC:Verifiche e sopralluoghi fissati negli ODS e nei verbali del gestionale",
    "X-WR-TIMEZONE:Europe/Rome",
    "REFRESH-INTERVAL;VALUE=DURATION:PT1H",
    "X-PUBLISHED-TTL:PT1H",
    ...TZ.split("\n"),
  ];
  for (const e of (data ?? []) as Array<Record<string, string>>) {
    if (!e.giorno) continue;
    righe.push("BEGIN:VEVENT", `UID:${e.uid}@gestione-cantieri`, `DTSTAMP:${ora}`);
    const hhmm = /^(\d{1,2}):(\d{2})/.exec(e.ora ?? "");
    if (hhmm) {
      const h = Number(hhmm[1]), m = Number(hhmm[2]);
      const inizio = `${ymd(e.giorno)}T${String(h).padStart(2, "0")}${String(m).padStart(2, "0")}00`;
      const fine = `${ymd(e.giorno)}T${String(Math.min(h + 1, 23)).padStart(2, "0")}${String(m).padStart(2, "0")}00`;
      righe.push(`DTSTART;TZID=Europe/Rome:${inizio}`, `DTEND;TZID=Europe/Rome:${fine}`);
    } else {
      righe.push(`DTSTART;VALUE=DATE:${ymd(e.giorno)}`, `DTEND;VALUE=DATE:${giornoDopo(e.giorno)}`);
    }
    righe.push(`SUMMARY:${testo(e.titolo)}`, `DESCRIPTION:${testo(e.descrizione)}`);
    if (e.luogo) righe.push(`LOCATION:${testo(e.luogo)}`);
    // promemoria: il giorno prima alle 9 (evento di un giorno intero) o un'ora prima
    righe.push("BEGIN:VALARM", "ACTION:DISPLAY", `DESCRIPTION:${testo(e.titolo)}`,
      hhmm ? "TRIGGER:-PT1H" : "TRIGGER:-PT15H", "END:VALARM", "END:VEVENT");
  }
  righe.push("END:VCALENDAR");
  return new Response(righe.map(piega).join("\r\n") + "\r\n", {
    headers: {
      "Content-Type": "text/calendar; charset=utf-8",
      "Content-Disposition": 'inline; filename="verifiche-cantieri.ics"',
      "Cache-Control": "no-cache",
    },
  });
});
