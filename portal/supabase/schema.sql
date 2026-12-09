-- Solarmaa-Portal (Stufen 1, 3 und 4): Datenbankstruktur für Supabase (Postgres)
-- Im Supabase-Dashboard unter «SQL Editor» einfügen und ausführen. Mehrfach ausführbar.
--
-- Sicherheitsmodell
--   * Jede Tabelle hat Row Level Security. Ohne passende Regel sieht niemand etwas.
--   * Solarmaa-Mitarbeitende stehen in «admins» und sehen alle Anlagen.
--   * Kunden sehen nur Anlagen, bei denen sie in «mitglieder» eingetragen sind.
--   * Die Pis schreiben nie direkt in Tabellen. Sie rufen pi_melden() mit ihrem geheimen
--     Anlagen-Token auf; gespeichert ist nur dessen SHA-256-Hash.
--   * Geschrieben wird ausschliesslich über die Funktionen unten (security definer).
--
-- Fernwartung (Stufe 3)
--   * Befehle anlegen, Konfiguration lesen, Pi-Token erneuern und Anlage löschen: nur Solarmaa-Konten
--     mit Zwei-Faktor-Anmeldung (aal2).
--   * Ein Pi erhält Befehle nur, wenn er in seiner Meldung fernwartung = true mitschickt
--     (ältere Programmversionen tun das nie und bekommen darum keine Befehle).
--   * Zustände eines Befehls:  offen -> gesendet -> erledigt | fehler      (Pi holt ab und quittiert)
--                              offen -> verfallen                          (nach einer Stunde, oder ersetzt)
--     «gesendet» ohne Quittung bleibt stehen, damit eine späte Quittung noch ankommt; das Portal
--     zeigt nach 45 Minuten «keine Quittung».
--   * Die Nutzlast (kann neue Passwörter enthalten) ist für niemanden lesbar und wird bei der
--     Herausgabe an den Pi, beim Verfallen und bei der Quittung gelöscht.
--
-- Anlagedoku (Entscheid E8)
--   * Dateien liegen im privaten Storage-Bucket «anlagedoku» unter <anlage_id>/<dokument_id>.<endung>;
--     der Dateiname des Nutzers kommt nie in den Pfad. Angaben dazu stehen in «dokumente».
--   * Hochladen, ändern, löschen und interne Dokumente sehen: nur Solarmaa-Konten mit Zwei-Faktor (aal2).
--     Kunden sehen nur fertige, als «auch für Kunde» freigegebene Dokumente ihrer Anlage.
--   * Zustände: hochladen -> fertig -> loeschen. Hochladen geht nur auf einen vorher mit
--     dokument_anlegen() reservierten Pfad (höchstens eine Stunde alt); fertig wird ein Dokument erst,
--     wenn die Datei im Bucket liegt und Typ und Grösse stimmen. Gelöscht wird die Zeile erst, wenn die
--     Datei weg ist. Über die normale Schnittstelle lässt sich eine fertige Datei nicht überschreiben
--     (keine update-Regel, dazu eine einschränkende Regel «update nie»). Restrisiko: Signierte Upload-Links
--     von Supabase (/object/upload/sign) werden nur beim Erzeugen geprüft (siehe docs/13-portal.md).
--   * Neben den erlaubenden Regeln (to authenticated) stehen einschränkende Regeln (as restrictive, für
--     alle Rollen): Auch eine künftige, zu weit gefasste Regel auf storage.objects öffnet den Bucket nicht.
--
-- Meldungen der Pis (Stufe 4, Teil 1)
--   * pi_melden() prüft jeden Wert selbst: Zahlen nur als JSON-Zahl im erlaubten Bereich (sonst null), Texte
--     gekürzt und ohne Steuerzeichen. Ein unsinniger Wert bricht die Meldung nie ab (sonst erschiene die
--     Anlage offline, und Fernbefehle blieben liegen).
--   * Vom Momentwert («live») wird nur gespeichert, was das Portal anzeigt (Liste in live_bereinigen()).
--     Schickt eine neue Pi-Version neue Felder, müssen sie dort nachgetragen werden, sonst kommen sie nicht an.

-- Ertrag gegen Planung (PVGIS, Stufe 4, Teil 2, Entscheid E10)
--   * Pro Anlage 12 erwartete Monatswerte in kWh aus der eigenen PVGIS-Planung von Solarmaa (kein Abruf).
--     Ein Satz Werte gilt für alle Jahre. Eintragen und löschen nur Solarmaa-Konten mit Zwei-Faktor
--     (pvgis_setzen(), pvgis_loeschen()); lesen wie die Anlage selbst (Kunde nur eigene Anlage).
--   * pvgis_vergleich() liefert pro Monat Erwartung, gemessene Produktion (Summe tageswerte.pv_wh) und
--     wie viele Tage Daten haben, nur bis gestern («heute» in Europe/Zurich). Bewertet wird in der Seite.

-- Wartung (Stufe 4, Teil 3, Entscheid E10)
--   * Pro Anlage Arbeiten mit Name, Intervall in Monaten und letztem Datum. Fällig am = letztes Datum + Intervall
--     (Monatsrechnung von Postgres: 31.01. + 1 Monat = 28./29.02.). Die Seite rechnet nie selbst.
--   * Status: ueberfaellig (fällig am vor heute), bald (fällig am bis heute + 30 Tage), ok, ohne_datum
--     (noch nie erledigt bzw. Datum unbekannt). «heute» gilt in Europe/Zurich.
--   * Tabellen für niemanden per REST lesbar; gelesen und geschrieben wird nur über die Funktionen unten.
--     Kunden sehen über wartung_liste() nur die Arbeiten ihrer Anlage mit sichtbar_kunde, ohne Bemerkung und
--     Person. Anlegen, Ändern, Löschen, «erledigt» und den Verlauf: nur Solarmaa-Konten mit Zwei-Faktor.
--   * Keine E-Mail (Entscheid von Tin vom 08.12.2026: Hinweise vorerst nur im Portal).

-- Nachrichten (Stufe 4, Teil 4, Entscheide E10, F12 bis F15)
--   * Pro Anlage ein Verlauf zwischen den Kundenkonten der Anlage und Solarmaa. Alle Kundenkonten der Anlage sehen
--     alle Nachrichten; als Absender von Solarmaa sehen Kunden nur «Solarmaa». Solarmaa liest und schreibt nur mit
--     Zwei-Faktor; Kunden brauchen keinen. Keine Anhänge, kein Löschen im Portal; mit der Anlage gelöscht.
--   * Text 1 bis 4000 Zeichen (nach dem Bereinigen); höchstens 10 Nachrichten pro Stunde und 30 in 24 Stunden pro
--     Konto und Anlage. «Gelesen» gilt pro Seite (Kunde bzw. Solarmaa), nicht pro Konto.
--   * Tabelle für niemanden per REST lesbar; nur über die Funktionen unten. Keine E-Mail (vorerst).

-- Update-Pakete für die Pis (Entscheid E9)
--   * Öffentlicher Storage-Bucket «pi-pakete»: <kanal>/freigabe.txt und <kanal>/solarmaa-dash-<version>.tar.gz.
--     Die Pakete enthalten keine Geheimnisse; geschützt sind sie durch die Signatur, die jeder Pi prüft.
--   * Hochladen nur über das Supabase-Dashboard. Für anon und authenticated gibt es keine erlaubende Regel,
--     dazu einschränkende Regeln: Auch eine künftige, zu weit gefasste Regel erlaubt dort kein Schreiben.

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- Tabellen
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade,
  erstellt timestamptz not null default now()
);

create table if not exists public.anlagen (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 120),
  ort text not null default '',
  kwp numeric not null default 0,
  token_hash text not null unique,
  erstellt timestamptz not null default now(),
  letzter_kontakt timestamptz,
  version text,
  live jsonb,          -- letzter Messwert vom Pi
  heute jsonb,         -- Tagessummen vom Pi
  status text,         -- "ok" | "fehler"
  stoerung boolean not null default false,
  abregelung jsonb,
  alarme jsonb not null default '[]'::jsonb
);

create table if not exists public.mitglieder (
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  email text not null default '',
  erstellt timestamptz not null default now(),
  primary key (anlage_id, user_id)
);

create table if not exists public.messwerte (       -- 5-Minuten-Mittel für die Tageskurve
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  ts timestamptz not null,
  pv_w real, load_w real, grid_w real, battery_w real, soc real, n int not null default 1,
  primary key (anlage_id, ts)
);

create table if not exists public.tageswerte (
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  tag date not null,
  pv_wh real not null default 0, load_wh real not null default 0, import_wh real not null default 0,
  export_wh real not null default 0, ev_wh real not null default 0,
  primary key (anlage_id, tag)
);

-- Stufe 4: Auto im Tagesverlauf, Batterie in den Tageswerten (null = vom Pi nicht gemeldet)
alter table public.messwerte add column if not exists ev_w real;
alter table public.tageswerte add column if not exists charge_wh real;
alter table public.tageswerte add column if not exists discharge_wh real;

-- Stufe 3: Fernwartung ist pro Anlage aus, bis der Pi sie meldet ([portal] fernwartung = true).
alter table public.anlagen add column if not exists fernwartung boolean not null default false;

-- Stufe 3: Fernwartung. Befehle vom Portal an den Pi und die (maskierte) Konfiguration des Pi.
create table if not exists public.befehle (
  id uuid primary key default gen_random_uuid(),
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  art text not null check (art in ('update', 'konfig')),
  nutzlast jsonb,                       -- wird bei Herausgabe, Verfall und Quittung gelöscht
  status text not null default 'offen' check (status in ('offen', 'gesendet', 'erledigt', 'fehler', 'verfallen')),
  ergebnis text,
  erstellt timestamptz not null default now(),
  erstellt_von text not null default '',
  gesendet_am timestamptz,
  erledigt_am timestamptz
);
create index if not exists befehle_anlage on public.befehle (anlage_id, erstellt desc);

create table if not exists public.anlagen_konfig (
  anlage_id uuid primary key references public.anlagen (id) on delete cascade,
  text text not null,                   -- Geheimnisse sind vom Pi durch ******** ersetzt
  stand timestamptz not null default now()
);

-- Anlagedoku: Angaben zu den Dateien im Bucket «anlagedoku». Eine Anlage mit Dokumenten lässt sich nicht
-- löschen (zuerst die Dokumente samt Dateien löschen, sonst blieben Dateien ohne Zeile im Bucket).
create table if not exists public.dokumente (
  id uuid primary key default gen_random_uuid(),
  anlage_id uuid not null references public.anlagen (id) on delete restrict,
  pfad text not null unique
    check (pfad ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](pdf|jpg|png|webp)$'),
  titel text not null check (char_length(titel) between 1 and 120),
  kategorie text not null default 'sonstiges' check (kategorie in ('schema', 'datenblatt', 'foto', 'protokoll', 'sonstiges')),
  dateiname text not null check (char_length(dateiname) between 1 and 120 and dateiname !~ '[[:cntrl:]/\\]'),
  typ text not null check (typ in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp')),
  groesse bigint check (groesse between 1 and 20971520),
  sichtbar_kunde boolean not null default false,
  status text not null default 'hochladen' check (status in ('hochladen', 'fertig', 'loeschen')),
  erstellt_von text not null default '',   -- für niemanden per REST lesbar
  erstellt timestamptz not null default now(),
  geaendert timestamptz
);
create index if not exists dokumente_anlage on public.dokumente (anlage_id, erstellt desc);

-- PVGIS: erwartete Monatswerte (kWh), Januar bis Dezember. Grenze 10 GWh pro Monat nur gegen Unsinn.
create table if not exists public.pvgis_erwartung (
  anlage_id uuid primary key references public.anlagen (id) on delete cascade,
  kwh numeric[] not null
    check (array_ndims(kwh) = 1 and array_lower(kwh, 1) = 1 and cardinality(kwh) = 12
           and array_position(kwh, null) is null and 0 <= all (kwh) and 10000000 >= all (kwh)),
  geaendert timestamptz not null default now(),
  geaendert_von text not null default ''       -- für niemanden per REST lesbar
);

-- Wartung: Arbeiten pro Anlage und der Verlauf «erledigt». Beides wird mit der Anlage gelöscht.
-- Name ohne Steuer- und Richtungszeichen (wie Gerätenamen in pi_melden()).
create table if not exists public.wartung_arbeiten (
  id uuid primary key default gen_random_uuid(),
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80 and name !~ '[\x01-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]'),
  intervall_monate int not null check (intervall_monate between 1 and 120),
  letztes_datum date,                          -- null = noch nie erledigt bzw. unbekannt
  sichtbar_kunde boolean not null default true,
  erstellt timestamptz not null default now(),
  geaendert timestamptz
);
create index if not exists wartung_arbeiten_anlage on public.wartung_arbeiten (anlage_id);

create table if not exists public.wartung_verlauf (
  id uuid primary key default gen_random_uuid(),
  arbeit_id uuid not null references public.wartung_arbeiten (id) on delete cascade,
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  datum date not null,
  bemerkung text not null default '' check (char_length(bemerkung) <= 500 and bemerkung !~ '[\x01-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]'),
  erledigt_von text not null default '',       -- für niemanden lesbar (auch nicht über wartung_verlauf())
  erstellt timestamptz not null default now()
);
create index if not exists wartung_verlauf_arbeit on public.wartung_verlauf (arbeit_id, datum desc);

-- Nachrichten zwischen Kunde und Solarmaa, pro Anlage. Werden mit der Anlage gelöscht, sonst nie (kein Löschen
-- im Portal). autor_email ist für Kunden nie sichtbar, wenn die Nachricht von Solarmaa stammt. Text: 1 bis 4000
-- Zeichen, ohne Steuer- und Richtungszeichen ausser dem Zeilenumbruch (bereinigt in nachricht_text()).
create table if not exists public.nachrichten (
  id uuid primary key default gen_random_uuid(),
  anlage_id uuid not null references public.anlagen (id) on delete cascade,
  von_solarmaa boolean not null,
  autor uuid references auth.users (id) on delete set null,   -- null: Konto inzwischen gelöscht
  autor_email text not null default '',
  text text not null check (char_length(text) between 1 and 4000
                            and text !~ '[\x01-\x09\x0b-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]'),
  erstellt timestamptz not null default now(),
  gelesen_solarmaa_am timestamptz,             -- Nachricht eines Kunden von Solarmaa gelesen
  gelesen_kunde_am timestamptz                 -- Nachricht von Solarmaa von einem Kundenkonto der Anlage gelesen
);
create index if not exists nachrichten_anlage on public.nachrichten (anlage_id, erstellt desc);
create index if not exists nachrichten_autor on public.nachrichten (autor, anlage_id, erstellt desc);

alter table public.befehle enable row level security;
alter table public.nachrichten enable row level security;
alter table public.wartung_arbeiten enable row level security;
alter table public.wartung_verlauf enable row level security;
alter table public.dokumente enable row level security;
alter table public.pvgis_erwartung enable row level security;
alter table public.anlagen_konfig enable row level security;
alter table public.admins enable row level security;
alter table public.anlagen enable row level security;
alter table public.mitglieder enable row level security;
alter table public.messwerte enable row level security;
alter table public.tageswerte enable row level security;

-- ---------------------------------------------------------------- Hilfsfunktionen
create or replace function public.ist_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

create or replace function public.darf_anlage(a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.ist_admin()
      or exists (select 1 from public.mitglieder where anlage_id = a and user_id = auth.uid());
$$;

-- Zwei-Faktor: Sitzung wurde mit zweitem Faktor bestätigt (Supabase setzt aal = aal2 im Token)
create or replace function public.hat_2fa() returns boolean
language sql stable as $$
  select coalesce(auth.jwt() ->> 'aal', '') = 'aal2';
$$;

-- ---------------------------------------------------------------- Leseregeln (RLS)
drop policy if exists befehle_lesen on public.befehle;
create policy befehle_lesen on public.befehle for select to authenticated
  using (public.ist_admin());

drop policy if exists konfig_lesen on public.anlagen_konfig;
create policy konfig_lesen on public.anlagen_konfig for select to authenticated
  using (public.ist_admin() and public.hat_2fa());

drop policy if exists admins_lesen on public.admins;
create policy admins_lesen on public.admins for select to authenticated
  using (user_id = auth.uid() or public.ist_admin());

drop policy if exists anlagen_lesen on public.anlagen;
create policy anlagen_lesen on public.anlagen for select to authenticated
  using (public.darf_anlage(id));

drop policy if exists mitglieder_lesen on public.mitglieder;
create policy mitglieder_lesen on public.mitglieder for select to authenticated
  using (user_id = auth.uid() or public.ist_admin());

drop policy if exists messwerte_lesen on public.messwerte;
create policy messwerte_lesen on public.messwerte for select to authenticated
  using (public.darf_anlage(anlage_id));

drop policy if exists tageswerte_lesen on public.tageswerte;
create policy tageswerte_lesen on public.tageswerte for select to authenticated
  using (public.darf_anlage(anlage_id));

-- Anlagedoku: Solarmaa nur mit Zwei-Faktor (darf_anlage() liesse Admins ohne zweiten Faktor durch),
-- Kunden nur Fertiges, Freigegebenes ihrer Anlage.
drop policy if exists dokumente_lesen on public.dokumente;
create policy dokumente_lesen on public.dokumente for select to authenticated
  using ((public.ist_admin() and public.hat_2fa())
         or (sichtbar_kunde and status = 'fertig'
             and exists (select 1 from public.mitglieder m where m.anlage_id = dokumente.anlage_id and m.user_id = auth.uid())));

drop policy if exists pvgis_lesen on public.pvgis_erwartung;
create policy pvgis_lesen on public.pvgis_erwartung for select to authenticated
  using (public.darf_anlage(anlage_id));

-- Rechte: nur lesen, und der Token-Hash ist für niemanden lesbar.
revoke all on public.admins, public.anlagen, public.mitglieder, public.messwerte, public.tageswerte from anon, authenticated;
revoke all on public.befehle, public.anlagen_konfig from anon, authenticated;
grant select on public.admins, public.mitglieder, public.messwerte, public.tageswerte, public.anlagen_konfig to authenticated;
-- Befehle: alles ausser der Nutzlast (kann neue Passwörter enthalten)
grant select (id, anlage_id, art, status, ergebnis, erstellt, erstellt_von, gesendet_am, erledigt_am) on public.befehle to authenticated;
grant select (id, name, ort, kwp, erstellt, letzter_kontakt, version, live, heute, status, stoerung, abregelung, alarme, fernwartung)
  on public.anlagen to authenticated;
-- Dokumente: alles ausser erstellt_von; geschrieben wird nur über die Funktionen unten
revoke all on public.dokumente from anon, authenticated;
grant select (id, anlage_id, pfad, titel, kategorie, dateiname, typ, groesse, sichtbar_kunde, status, erstellt, geaendert)
  on public.dokumente to authenticated;
-- PVGIS: alles ausser geaendert_von; geschrieben wird nur über pvgis_setzen() und pvgis_loeschen()
revoke all on public.pvgis_erwartung from anon, authenticated;
grant select (anlage_id, kwh, geaendert) on public.pvgis_erwartung to authenticated;
-- Wartung: keine Regel, kein Recht. Lesen und Schreiben nur über die Funktionen (security definer) unten.
revoke all on public.wartung_arbeiten, public.wartung_verlauf from anon, authenticated;
-- Nachrichten: ebenso nur über die Funktionen unten.
revoke all on public.nachrichten from anon, authenticated;

-- ---------------------------------------------------------------- Pi meldet Daten
-- Zahl aus einem JSON-Objekt: nur eine JSON-Zahl zwischen lo und hi, sonst null. Wirft nie
-- (Text, fehlender Schlüssel, kein Objekt, riesige Zahl: alles null).
create or replace function public.zahl(j jsonb, k text, lo real, hi real) returns real
language plpgsql immutable set search_path = pg_catalog as $$
declare v numeric;
begin
  if jsonb_typeof(j) is distinct from 'object' or jsonb_typeof(j -> k) is distinct from 'number' then
    return null;
  end if;
  v := (j -> k)::numeric;             -- JSON kennt weder NaN noch Unendlich; numeric fasst jede JSON-Zahl
  if v between lo::numeric and hi::numeric then return v::real; end if;
  return null;
exception when others then
  return null;
end;
$$;

-- Text aus einem JSON-Objekt: nur ein JSON-Text, ohne Steuer- und Richtungszeichen, getrimmt, höchstens n Zeichen.
create or replace function public.text_wert(j jsonb, k text, n int) returns text
language plpgsql immutable set search_path = pg_catalog as $$
begin
  if jsonb_typeof(j) is distinct from 'object' or jsonb_typeof(j -> k) is distinct from 'string' then
    return null;
  end if;
  return nullif(left(btrim(regexp_replace(j ->> k, '[\x01-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]', '', 'g')), n), '');
exception when others then
  return null;
end;
$$;

-- Momentwert des Pi bereinigen: nur die Felder, die das Portal (neue und ältere Seite) liest.
-- Neue Felder einer künftigen Pi-Version hier nachtragen (siehe auch pi/solarmaa_dash/portal.py).
-- Grenzen nur gegen Unsinn: Leistungen ±10 MW, Ladestand 0–100 %. Höchstens 20 Verbraucher.
-- art: nur die Werte, die der Pi-Code setzt (sources.py: "wallbox", sonst "geraet").
create or replace function public.live_bereinigen(l jsonb) returns jsonb
language plpgsql immutable set search_path = pg_catalog, public as $$
declare v jsonb := null;
begin
  if jsonb_typeof(l) is distinct from 'object' then return null; end if;
  if jsonb_typeof(l -> 'verbraucher') = 'array' then
    select jsonb_agg(jsonb_build_object(
             'name', public.text_wert(e, 'name', 60),
             'art', case when e ->> 'art' = 'wallbox' then 'wallbox' else 'geraet' end,
             'w', public.zahl(e, 'w', -10000000, 10000000),
             'status', public.text_wert(e, 'status', 40),
             'laedt', case when jsonb_typeof(e -> 'laedt') = 'boolean' then (e -> 'laedt')::boolean end)
           order by i)
      into v
      from jsonb_array_elements(l -> 'verbraucher') with ordinality x(e, i)
     where i <= 20 and jsonb_typeof(e) = 'object';
  end if;
  return jsonb_build_object(
    'pv_w', public.zahl(l, 'pv_w', -10000000, 10000000),
    'load_w', public.zahl(l, 'load_w', -10000000, 10000000),
    'grid_w', public.zahl(l, 'grid_w', -10000000, 10000000),
    'battery_w', public.zahl(l, 'battery_w', -10000000, 10000000),
    'soc', public.zahl(l, 'soc', 0, 100),
    'soc_geschaetzt', coalesce(l -> 'soc_geschaetzt' = 'true'::jsonb, false),
    'verbraucher', v);
exception when others then
  return null;
end;
$$;

-- Tagessummen des Pi bereinigen (0 bis 100 MWh je Wert; day nur als gültiges Datum JJJJ-MM-TT).
create or replace function public.heute_bereinigen(h jsonb) returns jsonb
language plpgsql immutable set search_path = pg_catalog, public as $$
declare v_tag date := null;
begin
  if jsonb_typeof(h) is distinct from 'object' then return null; end if;
  if (h ->> 'day') ~ '^\d{4}-\d{2}-\d{2}$' then
    begin
      v_tag := (h ->> 'day')::date;
    exception when others then
      v_tag := null;
    end;
  end if;
  return jsonb_build_object(
    'day', to_char(v_tag, 'YYYY-MM-DD'),
    'pv_wh', public.zahl(h, 'pv_wh', 0, 100000000),
    'load_wh', public.zahl(h, 'load_wh', 0, 100000000),
    'import_wh', public.zahl(h, 'import_wh', 0, 100000000),
    'export_wh', public.zahl(h, 'export_wh', 0, 100000000),
    'charge_wh', public.zahl(h, 'charge_wh', 0, 100000000),
    'discharge_wh', public.zahl(h, 'discharge_wh', 0, 100000000),
    'ev_wh', public.zahl(h, 'ev_wh', 0, 100000000));
exception when others then
  return null;
end;
$$;

create or replace function public.pi_melden(p_token text, p_daten jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  a_id uuid;
  l jsonb := public.live_bereinigen(p_daten -> 'live');
  h jsonb := public.heute_bereinigen(p_daten -> 'heute');
  v_ev real;
  slot timestamptz := to_timestamp(floor(extract(epoch from now()) / 300) * 300);
  v_befehle jsonb := '[]'::jsonb;
  -- Textvergleich statt Cast: ein unsinniger Wert bricht die Meldung nicht ab, sondern gilt als «aus»
  v_fern boolean := coalesce((p_daten ->> 'fernwartung') = 'true', false);
begin
  if p_token is null or length(p_token) < 20 or pg_column_size(p_daten) > 60000 then
    raise exception 'ungueltig' using errcode = '22023';
  end if;
  select id into a_id from public.anlagen where token_hash = encode(digest(p_token, 'sha256'), 'hex');
  if a_id is null then
    perform pg_sleep(0.5);
    raise exception 'unbekannte Anlage' using errcode = '28000';
  end if;

  update public.anlagen set
    letzter_kontakt = now(),
    version = left(p_daten ->> 'version', 40),
    live = l, heute = h,
    status = left(p_daten ->> 'status', 20),
    stoerung = coalesce((p_daten ->> 'stoerung') = 'true', false),
    abregelung = case when jsonb_typeof(p_daten -> 'abregelung') = 'object' then p_daten -> 'abregelung' end,
    alarme = case when jsonb_typeof(p_daten -> 'alarme') = 'array' then p_daten -> 'alarme' else '[]'::jsonb end,
    fernwartung = v_fern
  where id = a_id;

  if l is not null then
    -- Auto: Summe der Wallboxen mit Messwert (null, wenn keine Wallbox einen Wert liefert)
    select sum((e ->> 'w')::real) into v_ev
      from jsonb_array_elements(case when jsonb_typeof(l -> 'verbraucher') = 'array' then l -> 'verbraucher' else '[]'::jsonb end) e
     where e ->> 'art' = 'wallbox' and jsonb_typeof(e -> 'w') = 'number';
    insert into public.messwerte as m (anlage_id, ts, pv_w, load_w, grid_w, battery_w, soc, ev_w)
    values (a_id, slot, (l ->> 'pv_w')::real, (l ->> 'load_w')::real, (l ->> 'grid_w')::real,
            (l ->> 'battery_w')::real, (l ->> 'soc')::real, v_ev)
    on conflict (anlage_id, ts) do update set
      pv_w = (coalesce(m.pv_w, 0) * m.n + coalesce(excluded.pv_w, 0)) / (m.n + 1),
      load_w = (coalesce(m.load_w, 0) * m.n + coalesce(excluded.load_w, 0)) / (m.n + 1),
      grid_w = case when excluded.grid_w is null then m.grid_w
                    else (coalesce(m.grid_w, 0) * m.n + excluded.grid_w) / (m.n + 1) end,
      battery_w = case when excluded.battery_w is null then m.battery_w
                       else (coalesce(m.battery_w, 0) * m.n + excluded.battery_w) / (m.n + 1) end,
      soc = coalesce(excluded.soc, m.soc),
      ev_w = case when excluded.ev_w is null then m.ev_w
                  else (coalesce(m.ev_w, 0) * m.n + excluded.ev_w) / (m.n + 1) end,
      n = m.n + 1;
  end if;

  if h ->> 'day' is not null then
    insert into public.tageswerte (anlage_id, tag, pv_wh, load_wh, import_wh, export_wh, ev_wh, charge_wh, discharge_wh)
    values (a_id, (h ->> 'day')::date, coalesce((h ->> 'pv_wh')::real, 0), coalesce((h ->> 'load_wh')::real, 0),
            coalesce((h ->> 'import_wh')::real, 0), coalesce((h ->> 'export_wh')::real, 0),
            coalesce((h ->> 'ev_wh')::real, 0), (h ->> 'charge_wh')::real, (h ->> 'discharge_wh')::real)
    on conflict (anlage_id, tag) do update set
      pv_wh = excluded.pv_wh, load_wh = excluded.load_wh, import_wh = excluded.import_wh,
      export_wh = excluded.export_wh, ev_wh = excluded.ev_wh,
      charge_wh = excluded.charge_wh, discharge_wh = excluded.discharge_wh;
  end if;
  -- Fernwartung: offene Befehle mitgeben (höchstens eine Stunde alt), als «gesendet» markieren.
  -- Die Nutzlast wird in derselben Transaktion gelöscht: Sie liegt nur, bis der Pi sie abholt.
  update public.befehle set status = 'verfallen', nutzlast = null
   where anlage_id = a_id and status = 'offen' and erstellt < now() - interval '1 hour';
  if v_fern then        -- nur an Pis, die Fernwartung eingeschaltet haben und Befehle verstehen
    with b as (
      select id, art, nutzlast, erstellt from public.befehle
       where anlage_id = a_id and status = 'offen' order by erstellt for update
    ), u as (
      update public.befehle x set status = 'gesendet', gesendet_am = now(), nutzlast = null
        from b where x.id = b.id
    )
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'art', art, 'nutzlast', nutzlast) order by erstellt), '[]'::jsonb)
      into v_befehle from b;
  end if;
  return jsonb_build_object('ok', true, 'befehle', v_befehle);
end;
$$;

-- ---------------------------------------------------------------- Verwaltung (nur Admins)
create or replace function public.anlage_anlegen(p_name text, p_ort text default '', p_kwp numeric default 0)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  tok text := encode(gen_random_bytes(24), 'hex');
  neu uuid;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  insert into public.anlagen (name, ort, kwp, token_hash)
  values (p_name, coalesce(p_ort, ''), coalesce(p_kwp, 0), encode(digest(tok, 'sha256'), 'hex'))
  returning id into neu;
  return jsonb_build_object('id', neu, 'token', tok);   -- Token wird nur dieses eine Mal angezeigt
end;
$$;

create or replace function public.anlage_token_neu(p_anlage uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare tok text := encode(gen_random_bytes(24), 'hex');
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  -- Mit einem neuen Token liessen sich sonst wartende Befehle abholen und eine Konfiguration unterschieben.
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  update public.anlagen set token_hash = encode(digest(tok, 'sha256'), 'hex') where id = p_anlage;
  if not found then raise exception 'Anlage nicht gefunden' using errcode = '02000'; end if;
  -- Was für den bisherigen Pi bestimmt war oder von ihm stammt, gilt für den neuen Token nicht.
  update public.befehle set status = 'verfallen', nutzlast = null where anlage_id = p_anlage and status = 'offen';
  delete from public.anlagen_konfig where anlage_id = p_anlage;
  return jsonb_build_object('id', p_anlage, 'token', tok);
end;
$$;

create or replace function public.anlage_loeschen(p_anlage uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  -- Dateien im Bucket hängen an den Zeilen in «dokumente»: zuerst diese samt Dateien löschen
  if exists (select 1 from public.dokumente where anlage_id = p_anlage) then
    raise exception 'Zuerst alle Dokumente der Anlage löschen' using errcode = 'P0001';
  end if;
  delete from public.anlagen where id = p_anlage;
end;
$$;

create or replace function public.mitglied_setzen(p_anlage uuid, p_email text, p_entfernen boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  select id into u from auth.users where lower(email) = lower(trim(p_email));
  if u is null then
    raise exception 'Kein Konto mit dieser E-Mail. Zuerst unter Authentication > Users anlegen oder einladen.'
      using errcode = '02000';
  end if;
  if p_entfernen then
    delete from public.mitglieder where anlage_id = p_anlage and user_id = u;
  else
    insert into public.mitglieder (anlage_id, user_id, email) values (p_anlage, u, lower(trim(p_email)))
    on conflict do nothing;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

-- ---------------------------------------------------------------- Fernwartung
-- Nur Solarmaa-Konten MIT Zwei-Faktor-Anmeldung dürfen Befehle an einen Pi schicken.
create or replace function public.befehl_anlegen(p_anlage uuid, p_art text, p_nutzlast jsonb default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare neu uuid; mail text; v_fern boolean;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  if p_art not in ('update', 'konfig') then raise exception 'unbekannter Befehl' using errcode = '22023'; end if;
  if p_art = 'konfig' and (p_nutzlast ->> 'text') is null then raise exception 'Konfiguration fehlt' using errcode = '22023'; end if;
  if pg_column_size(p_nutzlast) > 250000 then raise exception 'zu gross' using errcode = '22023'; end if;
  -- Aufräumen für alle Anlagen: Was eine Stunde nicht abgeholt wurde, verfällt samt Nutzlast
  -- (auch wenn der betreffende Pi sich nie mehr meldet).
  update public.befehle set status = 'verfallen', nutzlast = null
   where status = 'offen' and erstellt < now() - interval '1 hour';
  select fernwartung into v_fern from public.anlagen where id = p_anlage;
  if not found then raise exception 'Anlage nicht gefunden' using errcode = '02000'; end if;
  if not v_fern then
    raise exception 'Fernwartung ist auf dieser Anlage nicht eingeschaltet' using errcode = 'P0001';
  end if;
  select email into mail from auth.users where id = auth.uid();
  -- ein noch nicht abgeholter Befehl derselben Art wird ersetzt
  update public.befehle set status = 'verfallen', nutzlast = null
   where anlage_id = p_anlage and art = p_art and status = 'offen';
  insert into public.befehle (anlage_id, art, nutzlast, erstellt_von)
  values (p_anlage, p_art, p_nutzlast, coalesce(mail, '')) returning id into neu;
  return neu;
end;
$$;

create or replace function public.pi_ergebnis(p_token text, p_befehl uuid, p_ok boolean, p_text text default '')
returns void language plpgsql security definer set search_path = public, extensions as $$
declare a_id uuid;
begin
  select id into a_id from public.anlagen where token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
  if a_id is null then raise exception 'unbekannte Anlage' using errcode = '28000'; end if;
  update public.befehle
     set status = case when p_ok then 'erledigt' else 'fehler' end, ergebnis = left(coalesce(p_text, ''), 2000),
         erledigt_am = now(), nutzlast = null
   where id = p_befehl and anlage_id = a_id and status = 'gesendet';
end;
$$;

create or replace function public.pi_konfig(p_token text, p_text text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare a_id uuid;
begin
  if length(coalesce(p_text, '')) > 200000 then raise exception 'zu gross' using errcode = '22023'; end if;
  select id into a_id from public.anlagen where token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
  if a_id is null then raise exception 'unbekannte Anlage' using errcode = '28000'; end if;
  insert into public.anlagen_konfig (anlage_id, text) values (a_id, p_text)
  on conflict (anlage_id) do update set text = excluded.text, stand = now();
end;
$$;

-- ---------------------------------------------------------------- Anlagedoku (nur Solarmaa mit Zwei-Faktor schreibt)
-- Prüfung für die Regeln auf storage.objects: Darf das angemeldete Konto die Datei p_name im Bucket
-- «anlagedoku» lesen, hochladen bzw. löschen? (Der Bucket wird in der Regel selbst geprüft.)
create or replace function public.darf_dokument(p_name text, p_aktion text default 'lesen') returns boolean
language sql stable security definer set search_path = public as $$
  select case p_aktion
    when 'lesen' then
      (public.ist_admin() and public.hat_2fa())
      or exists (select 1 from public.dokumente d
                   join public.mitglieder m on m.anlage_id = d.anlage_id and m.user_id = auth.uid()
                  where d.pfad = p_name and d.status = 'fertig' and d.sichtbar_kunde)
    when 'hochladen' then
      public.ist_admin() and public.hat_2fa()
      and exists (select 1 from public.dokumente d
                   where d.pfad = p_name and d.status = 'hochladen' and d.erstellt > now() - interval '1 hour'
                     and (storage.foldername(p_name))[1] = d.anlage_id::text)
    when 'loeschen' then
      public.ist_admin() and public.hat_2fa()
      and exists (select 1 from public.dokumente d where d.pfad = p_name and d.status in ('loeschen', 'hochladen'))
    else false
  end;
$$;

-- Prüft Admin + Zwei-Faktor; wirft sonst 42501
create or replace function public.dokument_recht() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
end;
$$;

-- Reserviert den Pfad für eine neue Datei. Danach lädt das Portal die Datei innerhalb einer Stunde genau
-- dorthin hoch und ruft dokument_fertig() auf.
create or replace function public.dokument_anlegen(p_anlage uuid, p_titel text, p_kategorie text, p_dateiname text,
                                                   p_typ text, p_groesse bigint, p_sichtbar boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  neu uuid := gen_random_uuid();
  v_name text := normalize(coalesce(p_dateiname, ''), nfc);
  v_titel text := btrim(coalesce(p_titel, ''));
  v_pfad text;
  mail text;
begin
  perform public.dokument_recht();
  if not exists (select 1 from public.anlagen where id = p_anlage) then
    raise exception 'Anlage nicht gefunden' using errcode = '02000';
  end if;
  if p_typ is null or p_typ not in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp') then
    raise exception 'Nur PDF, JPEG, PNG oder WebP' using errcode = '22023';
  end if;
  if p_groesse is null or p_groesse < 1 or p_groesse > 20971520 then
    raise exception 'Datei leer oder groesser als 20 MB' using errcode = '22023';
  end if;
  if char_length(v_name) not between 1 and 120 or v_name ~ '[[:cntrl:]/\\]' then
    raise exception 'Ungueltiger Dateiname' using errcode = '22023';
  end if;
  if char_length(v_titel) not between 1 and 120 then
    raise exception 'Titel fehlt oder ist laenger als 120 Zeichen' using errcode = '22023';
  end if;
  if coalesce(p_kategorie, 'sonstiges') not in ('schema', 'datenblatt', 'foto', 'protokoll', 'sonstiges') then
    raise exception 'Unbekannte Kategorie' using errcode = '22023';
  end if;
  v_pfad := p_anlage::text || '/' || neu::text || '.'
            || case p_typ when 'application/pdf' then 'pdf' when 'image/jpeg' then 'jpg' when 'image/png' then 'png' else 'webp' end;
  select email into mail from auth.users where id = auth.uid();
  insert into public.dokumente (id, anlage_id, pfad, titel, kategorie, dateiname, typ, groesse, sichtbar_kunde, erstellt_von)
  values (neu, p_anlage, v_pfad, v_titel, coalesce(p_kategorie, 'sonstiges'), v_name, p_typ, p_groesse,
          coalesce(p_sichtbar, false), coalesce(mail, ''));
  return jsonb_build_object('id', neu, 'pfad', v_pfad);
end;
$$;

-- Datei liegt im Bucket: Typ und Grösse prüfen (Angaben von Supabase Storage), dann fertig.
create or replace function public.dokument_fertig(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d public.dokumente; v_typ text; v_groesse bigint;
begin
  perform public.dokument_recht();
  select * into d from public.dokumente where id = p_id for update;
  if not found then raise exception 'Dokument nicht gefunden' using errcode = '02000'; end if;
  if d.status = 'fertig' then return jsonb_build_object('id', d.id, 'groesse', d.groesse); end if;
  if d.status <> 'hochladen' then raise exception 'Dokument wird geloescht' using errcode = 'P0001'; end if;
  -- Feldnamen size und mimetype wie von Supabase Storage geschrieben (am echten Projekt ungeprüft)
  select o.metadata ->> 'mimetype', case when (o.metadata ->> 'size') ~ '^[0-9]{1,12}$' then (o.metadata ->> 'size')::bigint end
    into v_typ, v_groesse
    from storage.objects o where o.bucket_id = 'anlagedoku' and o.name = d.pfad;
  if not found then raise exception 'Datei fehlt im Speicher, bitte erneut hochladen' using errcode = 'P0001'; end if;
  if v_typ is distinct from d.typ then raise exception 'Dateityp passt nicht' using errcode = '22023'; end if;
  if v_groesse is null or v_groesse < 1 or v_groesse > 20971520 then
    raise exception 'Datei leer oder groesser als 20 MB' using errcode = '22023';
  end if;
  update public.dokumente set status = 'fertig', groesse = v_groesse, geaendert = now() where id = p_id;
  return jsonb_build_object('id', d.id, 'groesse', v_groesse);
end;
$$;

create or replace function public.dokument_aendern(p_id uuid, p_titel text default null, p_kategorie text default null,
                                                   p_sichtbar boolean default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_titel text := btrim(p_titel);
begin
  perform public.dokument_recht();
  if v_titel is not null and char_length(v_titel) not between 1 and 120 then
    raise exception 'Titel fehlt oder ist laenger als 120 Zeichen' using errcode = '22023';
  end if;
  if p_kategorie is not null and p_kategorie not in ('schema', 'datenblatt', 'foto', 'protokoll', 'sonstiges') then
    raise exception 'Unbekannte Kategorie' using errcode = '22023';
  end if;
  update public.dokumente
     set titel = coalesce(v_titel, titel), kategorie = coalesce(p_kategorie, kategorie),
         sichtbar_kunde = coalesce(p_sichtbar, sichtbar_kunde), geaendert = now()
   where id = p_id and status in ('hochladen', 'fertig');
  if not found then raise exception 'Dokument nicht gefunden' using errcode = '02000'; end if;
end;
$$;

-- Löschen in zwei Schritten: zuerst für Kunden verbergen und die Datei zum Löschen freigeben, dann
-- (nachdem das Portal die Datei im Bucket gelöscht hat) die Zeile entfernen.
create or replace function public.dokument_loeschen_beginnen(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.dokument_recht();
  update public.dokumente set status = 'loeschen', geaendert = now() where id = p_id;
  if not found then raise exception 'Dokument nicht gefunden' using errcode = '02000'; end if;
end;
$$;

create or replace function public.dokument_loeschen(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare d public.dokumente;
begin
  perform public.dokument_recht();
  select * into d from public.dokumente where id = p_id for update;
  if not found then raise exception 'Dokument nicht gefunden' using errcode = '02000'; end if;
  if d.status not in ('loeschen', 'hochladen') then
    raise exception 'Zuerst das Loeschen beginnen' using errcode = 'P0001';
  end if;
  if exists (select 1 from storage.objects o where o.bucket_id = 'anlagedoku' and o.name = d.pfad) then
    raise exception 'Datei noch vorhanden, erneut versuchen' using errcode = 'P0001';
  end if;
  delete from public.dokumente where id = p_id;
end;
$$;

-- ---------------------------------------------------------------- Ertrag gegen Planung (PVGIS)
-- Erwartete Monatswerte setzen (ersetzt einen bestehenden Satz). Nur Solarmaa mit Zwei-Faktor.
create or replace function public.pvgis_setzen(p_anlage uuid, p_kwh numeric[])
returns void language plpgsql security definer set search_path = public as $$
declare mail text; v numeric[];
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  if not exists (select 1 from public.anlagen where id = p_anlage) then
    raise exception 'Anlage nicht gefunden' using errcode = '02000';
  end if;
  if p_kwh is null or array_ndims(p_kwh) is distinct from 1 or cardinality(p_kwh) <> 12 then
    raise exception 'Genau 12 Monatswerte noetig' using errcode = '22023';
  end if;
  -- NaN ist bei numeric grösser als jede Zahl und fällt damit an der oberen Grenze heraus
  if array_position(p_kwh, null) is not null or not (0 <= all (p_kwh) and 10000000 >= all (p_kwh)) then
    raise exception 'Jeder Monatswert muss zwischen 0 und 10000000 kWh liegen' using errcode = '22023';
  end if;
  v := array(select x from unnest(p_kwh) with ordinality u(x, i) order by i);    -- Index ab 1
  select email into mail from auth.users where id = auth.uid();
  insert into public.pvgis_erwartung (anlage_id, kwh, geaendert, geaendert_von)
  values (p_anlage, v, now(), coalesce(mail, ''))
  on conflict (anlage_id) do update set kwh = excluded.kwh, geaendert = excluded.geaendert, geaendert_von = excluded.geaendert_von;
end;
$$;

create or replace function public.pvgis_loeschen(p_anlage uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  delete from public.pvgis_erwartung where anlage_id = p_anlage;
end;
$$;

-- Rechnung für pvgis_vergleich() mit festem «heute» (für die Tests). Prüft keine Rechte: für niemanden
-- freigegeben, nur über pvgis_vergleich() erreichbar. Pro Monat:
--   erwartet_kwh         Wert aus pvgis_erwartung (null ohne Eintrag)
--   ist_kwh              Summe tageswerte.pv_wh / 1000 vom Monatsanfang bis gestern (null ohne einen Tag mit Daten)
--   tage_mit_daten       Tage mit einer Zeile in tageswerte in diesem Zeitraum
--   tage_im_monat        Tage vom Monatsanfang bis gestern (ganzer Monat, wenn vorbei; 0 für künftige Monate)
--   tage_gesamt          Tage des ganzen Monats
--   tage_seit_anbindung  wie tage_im_monat, aber erst ab dem ersten Tag mit Daten der Anlage (0 vor der Anbindung)
create or replace function public.pvgis_rechnen(p_anlage uuid, p_jahr int, p_heute date)
returns jsonb language plpgsql stable set search_path = public as $$
declare
  v_erste date; v_kwh numeric[]; v_geaendert timestamptz; v_monate jsonb := '[]'::jsonb;
  m int; v_beginn date; v_ende date; v_bis date; v_ist numeric; v_n int;
begin
  -- Tage ab heute zählen nicht (auch nicht ein falsches Datum einer Pi-Uhr in der Zukunft)
  select min(tag) into v_erste from public.tageswerte where anlage_id = p_anlage and tag < p_heute;
  select kwh, geaendert into v_kwh, v_geaendert from public.pvgis_erwartung where anlage_id = p_anlage;
  for m in 1..12 loop
    v_beginn := make_date(p_jahr, m, 1);
    v_ende := (v_beginn + interval '1 month')::date - 1;
    v_bis := least(v_ende, p_heute - 1);
    select sum(pv_wh::numeric) / 1000, count(*) into v_ist, v_n
      from public.tageswerte where anlage_id = p_anlage and tag between v_beginn and v_bis;
    v_monate := v_monate || jsonb_build_object(
      'monat', m,
      'erwartet_kwh', v_kwh[m],
      'ist_kwh', case when v_n > 0 then round(v_ist, 3) end,
      'tage_mit_daten', v_n,
      'tage_im_monat', greatest(0, v_bis - v_beginn + 1),
      'tage_gesamt', v_ende - v_beginn + 1,
      'tage_seit_anbindung', case when v_erste is null then 0 else greatest(0, v_bis - greatest(v_beginn, v_erste) + 1) end);
  end loop;
  return jsonb_build_object('jahr', p_jahr, 'heute', p_heute, 'erste_daten', v_erste,
                            'erwartung', v_kwh is not null, 'geaendert', v_geaendert, 'monate', v_monate);
end;
$$;

-- Vergleich eines Jahres für die Seite: Kunde nur eigene Anlage, Solarmaa jede, sonst niemand.
create or replace function public.pvgis_vergleich(p_anlage uuid, p_jahr int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_heute date := (now() at time zone 'Europe/Zurich')::date;
begin
  if auth.uid() is null or p_anlage is null or not public.darf_anlage(p_anlage) then
    raise exception 'kein Zugriff' using errcode = '42501';
  end if;
  if p_jahr is null or p_jahr < 2000 or p_jahr > extract(year from v_heute)::int + 1 then
    raise exception 'Jahr ungueltig' using errcode = '22023';
  end if;
  return public.pvgis_rechnen(p_anlage, p_jahr, v_heute);
end;
$$;

-- ---------------------------------------------------------------- Wartung (Stufe 4, Teil 3)
-- Fälligkeit einer Arbeit. Prüft keine Rechte: für niemanden freigegeben, nur über die Funktionen unten
-- erreichbar. Monatsrechnung von Postgres: Gibt es den Tag im Zielmonat nicht, gilt der letzte Tag des Monats
-- (31.01. + 1 Monat = 28.02. bzw. 29.02., 29.02. + 12 Monate = 28.02.).
create or replace function public.wartung_faellig_am(p_letztes date, p_monate int) returns date
language sql immutable set search_path = pg_catalog as $$
  select (p_letztes + make_interval(months => p_monate))::date;
$$;

-- Status: ohne_datum | ueberfaellig (fällig am vor heute) | bald (fällig am bis heute + p_tage) | ok
create or replace function public.wartung_status(p_faellig date, p_heute date, p_tage int) returns text
language sql immutable set search_path = pg_catalog as $$
  select case when p_faellig is null then 'ohne_datum'
              when p_faellig < p_heute then 'ueberfaellig'
              when p_faellig <= p_heute + p_tage then 'bald'
              else 'ok' end;
$$;

create or replace function public.wartung_heute() returns date
language sql stable set search_path = pg_catalog as $$
  select (now() at time zone 'Europe/Zurich')::date;
$$;

-- Name und Bemerkung: getrimmt; Steuer- und Richtungszeichen werden abgelehnt (nicht still entfernt).
create or replace function public.wartung_text_ok(p_text text) returns boolean
language sql immutable set search_path = pg_catalog as $$
  select p_text !~ '[\x01-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]';
$$;

-- Arbeiten einer Anlage für die Seite: { heute, arbeiten: [ {id, name, intervall_monate, letztes_datum,
-- faellig_am, status, sichtbar_kunde} ] }. Kunde nur eigene Anlage und nur Arbeiten mit sichtbar_kunde.
-- Solarmaa jede Anlage; interne Arbeiten («nur Solarmaa») nur mit Zwei-Faktor (wie interne Dokumente, E8).
-- Ohne Zwei-Faktor sagt intern_verborgen (nur für Solarmaa) bloss, ob es solche gibt (keine Zahl, keine Namen).
-- Bemerkungen und wer erledigt hat, stehen nie darin.
create or replace function public.wartung_liste(p_anlage uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_heute date := public.wartung_heute(); v_admin boolean := public.ist_admin();
  v_intern boolean := public.ist_admin() and public.hat_2fa(); v jsonb; v_kopf jsonb;
begin
  if auth.uid() is null or p_anlage is null or not public.darf_anlage(p_anlage) then
    raise exception 'kein Zugriff' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'name', x.name, 'intervall_monate', x.intervall_monate, 'letztes_datum', x.letztes_datum,
           'faellig_am', x.faellig, 'status', public.wartung_status(x.faellig, v_heute, 30), 'sichtbar_kunde', x.sichtbar_kunde)
         order by x.faellig nulls first, x.name, x.id), '[]'::jsonb)
    into v
    from (select a.*, public.wartung_faellig_am(a.letztes_datum, a.intervall_monate) as faellig
            from public.wartung_arbeiten a
           where a.anlage_id = p_anlage and (v_intern or a.sichtbar_kunde)) x;
  v_kopf := jsonb_build_object('heute', v_heute, 'arbeiten', v);
  if v_admin then
    v_kopf := v_kopf || jsonb_build_object('intern_verborgen', not v_intern and exists (
      select 1 from public.wartung_arbeiten where anlage_id = p_anlage and not sichtbar_kunde));
  end if;
  return v_kopf;
end;
$$;

-- Arbeit anlegen (p_id null) oder ändern. Nur Solarmaa mit Zwei-Faktor. Das letzte Datum lässt sich hier frei
-- setzen oder leeren (Korrektur); nie in der Zukunft. Gibt die id zurück.
create or replace function public.wartung_setzen(p_id uuid, p_anlage uuid, p_name text, p_intervall int,
  p_letztes date, p_sichtbar boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_name text := btrim(coalesce(p_name, '')); v_id uuid;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  if p_anlage is null or not exists (select 1 from public.anlagen where id = p_anlage) then
    raise exception 'Anlage nicht gefunden' using errcode = '02000';
  end if;
  if char_length(v_name) not between 1 and 80 or not public.wartung_text_ok(v_name) then
    raise exception 'Name: 1 bis 80 Zeichen, ohne Steuerzeichen' using errcode = '22023';
  end if;
  if p_intervall is null or p_intervall not between 1 and 120 then
    raise exception 'Intervall: 1 bis 120 Monate' using errcode = '22023';
  end if;
  if p_letztes is not null and (p_letztes > public.wartung_heute() or p_letztes < date '2000-01-01') then
    raise exception 'Datum nicht in der Zukunft und nicht vor 2000' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.wartung_arbeiten (anlage_id, name, intervall_monate, letztes_datum, sichtbar_kunde)
    values (p_anlage, v_name, p_intervall, p_letztes, coalesce(p_sichtbar, true))
    returning id into v_id;
  else
    -- nie in eine andere Anlage verschieben
    update public.wartung_arbeiten
       set name = v_name, intervall_monate = p_intervall, letztes_datum = p_letztes,
           sichtbar_kunde = coalesce(p_sichtbar, sichtbar_kunde), geaendert = now()
     where id = p_id and anlage_id = p_anlage
    returning id into v_id;
    if v_id is null then raise exception 'Arbeit nicht gefunden' using errcode = '02000'; end if;
  end if;
  return v_id;
end;
$$;

-- Arbeit samt Verlauf löschen. Nur Solarmaa mit Zwei-Faktor.
create or replace function public.wartung_loeschen(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  delete from public.wartung_arbeiten where id = p_id;
  if not found then raise exception 'Arbeit nicht gefunden' using errcode = '02000'; end if;
end;
$$;

-- Arbeit als erledigt eintragen (Standard: heute). Nur Solarmaa mit Zwei-Faktor. Datum nicht in der Zukunft.
-- Das letzte Datum wird das spätere von bisher und neu: Ein nachgetragener älterer Einsatz steht im Verlauf,
-- verschiebt die Fälligkeit aber nicht nach vorne.
create or replace function public.wartung_erledigt(p_id uuid, p_datum date default null, p_bemerkung text default '')
returns void language plpgsql security definer set search_path = public as $$
declare
  v_heute date := public.wartung_heute(); v_datum date := coalesce(p_datum, public.wartung_heute());
  v_bem text := btrim(coalesce(p_bemerkung, '')); v_anlage uuid; mail text;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  if v_datum > v_heute or v_datum < date '2000-01-01' then
    raise exception 'Datum nicht in der Zukunft und nicht vor 2000' using errcode = '22023';
  end if;
  if char_length(v_bem) > 500 or not public.wartung_text_ok(v_bem) then
    raise exception 'Bemerkung: hoechstens 500 Zeichen, ohne Steuerzeichen' using errcode = '22023';
  end if;
  select anlage_id into v_anlage from public.wartung_arbeiten where id = p_id for update;
  if v_anlage is null then raise exception 'Arbeit nicht gefunden' using errcode = '02000'; end if;
  select email into mail from auth.users where id = auth.uid();
  insert into public.wartung_verlauf (arbeit_id, anlage_id, datum, bemerkung, erledigt_von)
  values (p_id, v_anlage, v_datum, v_bem, coalesce(mail, ''));
  update public.wartung_arbeiten set letztes_datum = greatest(letztes_datum, v_datum), geaendert = now() where id = p_id;
end;
$$;

-- Verlauf einer Arbeit (neueste zuerst, höchstens 100). Nur Solarmaa mit Zwei-Faktor. Ohne erledigt_von.
create or replace function public.wartung_verlauf(p_arbeit uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'datum', x.datum, 'bemerkung', x.bemerkung, 'erstellt', x.erstellt)
                            order by x.datum desc, x.erstellt desc), '[]'::jsonb)
    into v
    from (select id, datum, bemerkung, erstellt from public.wartung_verlauf where arbeit_id = p_arbeit
           order by datum desc, erstellt desc limit 100) x;
  return v;
end;
$$;

-- Fällige Arbeiten pro Anlage für die Anlagenliste: nur Anlagen mit mindestens einer überfälligen, bald fälligen
-- (bis heute + p_tage_voraus) oder datumlosen Arbeit. Nur Solarmaa. Zwei-Faktor ist hier nicht nötig: Es kommen
-- nur Zahlen pro Anlage heraus (keine Namen, keine Bemerkungen); so sieht Solarmaa Fälliges schon vor der
-- Zwei-Faktor-Bestätigung. (Die Arbeiten selbst zeigt wartung_liste() ohne Zwei-Faktor nur ohne die internen.)
create or replace function public.wartung_faellig(p_tage_voraus int default 30)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_heute date := public.wartung_heute(); v jsonb;
begin
  if not public.ist_admin() then raise exception 'nur fuer Solarmaa' using errcode = '42501'; end if;
  if p_tage_voraus is null or p_tage_voraus not between 0 and 365 then
    raise exception 'Vorlauf: 0 bis 365 Tage' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('anlage_id', s.anlage_id, 'ueberfaellig', s.ueberfaellig, 'bald', s.bald,
                                               'ohne_datum', s.ohne_datum, 'anzahl', s.ueberfaellig + s.bald + s.ohne_datum)
                            order by s.anlage_id), '[]'::jsonb)
    into v
    from (select anlage_id,
                 count(*) filter (where st = 'ueberfaellig')::int as ueberfaellig,
                 count(*) filter (where st = 'bald')::int as bald,
                 count(*) filter (where st = 'ohne_datum')::int as ohne_datum
            from (select anlage_id, public.wartung_status(public.wartung_faellig_am(letztes_datum, intervall_monate), v_heute, p_tage_voraus) as st
                    from public.wartung_arbeiten) a
           where st <> 'ok'
           group by anlage_id) s;
  return v;
end;
$$;

-- ---------------------------------------------------------------- Nachrichten (Stufe 4, Teil 4)
-- Text bereinigen: Zeilenende \r\n und \r werden \n, Tabulator wird Leerzeichen; übrige Steuer- und Richtungszeichen
-- werden entfernt (nicht abgelehnt: sie sind unsichtbar und kommen beim Einfügen aus anderen Programmen mit, eine
-- Ablehnung wäre für Kunden nicht verständlich). Danach Leerzeichen und Zeilenumbrüche am Anfang und Ende weg.
-- Prüft keine Rechte: für niemanden freigegeben.
create or replace function public.nachricht_text(p_text text) returns text
language sql immutable set search_path = pg_catalog as $$
  select btrim(regexp_replace(replace(replace(replace(coalesce(p_text, ''), E'\r\n', E'\n'), E'\r', E'\n'), E'\t', ' '),
                              '[\x01-\x09\x0b-\x1f\x7f-\x9f‎‏‪-‮⁦-⁩]', '', 'g'), E' \n');
$$;

-- Rolle des angemeldeten Kontos für die Nachrichten einer Anlage: 'solarmaa' (nur mit Zwei-Faktor), 'kunde'
-- (Mitglied der Anlage) oder Fehler 42501. Prüft keine Rechte weiter: für niemanden freigegeben.
create or replace function public.nachricht_rolle(p_anlage uuid) returns text
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or p_anlage is null then raise exception 'kein Zugriff' using errcode = '42501'; end if;
  if public.ist_admin() then
    if not public.hat_2fa() then raise exception 'Zwei-Faktor-Anmeldung noetig' using errcode = '42501'; end if;
    if not exists (select 1 from public.anlagen where id = p_anlage) then
      raise exception 'Anlage nicht gefunden' using errcode = '02000';
    end if;
    return 'solarmaa';
  end if;
  if exists (select 1 from public.mitglieder where anlage_id = p_anlage and user_id = auth.uid()) then return 'kunde'; end if;
  raise exception 'kein Zugriff' using errcode = '42501';
end;
$$;

-- Nachricht senden. Kunde nur in eine eigene Anlage, Solarmaa nur mit Zwei-Faktor. Höchstens 10 Nachrichten pro
-- Stunde und 30 in 24 Stunden pro Konto und Anlage (gleitend gezählt; die Sperre pro Konto und Anlage verhindert,
-- dass gleichzeitige Aufrufe die Grenze überspringen). Ein Text über 20000 Zeichen wird schon vor dem Bereinigen
-- abgelehnt (keine Arbeit an beliebig langen Eingaben). Gibt { id, erstellt } zurück.
create or replace function public.nachricht_senden(p_anlage uuid, p_text text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_rolle text := public.nachricht_rolle(p_anlage); v_text text;
  v_uid uuid := auth.uid(); v_stunde int; v_tag int; mail text; v_id uuid; v_erstellt timestamptz;
begin
  if char_length(p_text) > 20000 then
    raise exception 'Die Nachricht ist zu lang (höchstens 4000 Zeichen).' using errcode = '22023';
  end if;
  v_text := public.nachricht_text(p_text);
  if char_length(v_text) = 0 then
    raise exception 'Die Nachricht ist leer.' using errcode = '22023';
  end if;
  if char_length(v_text) > 4000 then
    raise exception 'Die Nachricht ist zu lang (höchstens 4000 Zeichen).' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('nachricht ' || v_uid::text || ' ' || p_anlage::text, 0));
  select count(*) filter (where erstellt > now() - interval '1 hour'), count(*)
    into v_stunde, v_tag
    from public.nachrichten where autor = v_uid and anlage_id = p_anlage and erstellt > now() - interval '24 hours';
  if v_stunde >= 10 then
    raise exception 'Sie haben in der letzten Stunde schon 10 Nachrichten gesendet. Bitte später erneut senden; Ihr Text bleibt stehen.'
      using errcode = 'P0001';
  end if;
  if v_tag >= 30 then
    raise exception 'Sie haben in den letzten 24 Stunden schon 30 Nachrichten gesendet. Bitte später erneut senden; Ihr Text bleibt stehen.'
      using errcode = 'P0001';
  end if;
  select email into mail from auth.users where id = v_uid;
  insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text)
  values (p_anlage, v_rolle = 'solarmaa', v_uid, coalesce(mail, ''), v_text)
  returning id, erstellt into v_id, v_erstellt;
  return jsonb_build_object('id', v_id, 'erstellt', v_erstellt);
end;
$$;

-- Verlauf einer Anlage, neueste zuerst: höchstens p_anzahl (1 bis 50) Nachrichten vor p_vor (null = die neuesten).
-- Sortiert wird nach (erstellt, id); mit p_vor_id (id der ältesten gezeigten Nachricht) wird nach diesem Paar
-- geschnitten, damit bei gleicher Zeit an der Seitengrenze keine Nachricht verloren geht. Ohne p_vor_id nur nach
-- der Zeit (ältere Seite). Nur eine Funktion mit Standardwerten, keine Überladung (PostgREST wählt sonst nicht
-- eindeutig); die frühere Fassung mit drei Parametern wird darum entfernt.
-- { nachrichten: [ {id, von_solarmaa, absender, eigene, text, erstellt, neu} ], mehr }. absender für Kunden:
-- «Solarmaa» (nie die E-Mail), «Sie» für eigene, sonst die E-Mail des anderen Kundenkontos. Für Solarmaa: «Sie»
-- für eigene, sonst die E-Mail (bei Solarmaa-Konten mit «Solarmaa» davor). Ohne gespeicherte E-Mail: «Kunde».
-- neu: von der Gegenseite und von der eigenen Seite noch nicht gelesen.
drop function if exists public.nachrichten_liste(uuid, timestamptz, int);
create or replace function public.nachrichten_liste(p_anlage uuid, p_vor timestamptz default null, p_anzahl int default 50,
                                                    p_vor_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_rolle text := public.nachricht_rolle(p_anlage); v_uid uuid := auth.uid(); v jsonb; v_mehr boolean;
begin
  if p_anzahl is null or p_anzahl not between 1 and 50 then
    raise exception 'Anzahl: 1 bis 50' using errcode = '22023';
  end if;
  -- eine Nachricht mehr lesen als verlangt: gibt es sie, gibt es ältere (mehr = true)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'von_solarmaa', x.von_solarmaa, 'eigene', x.autor is not distinct from v_uid,
           'absender', case when x.autor is not distinct from v_uid then 'Sie'
                            when x.von_solarmaa and v_rolle = 'kunde' then 'Solarmaa'
                            when x.von_solarmaa then 'Solarmaa (' || coalesce(nullif(x.autor_email, ''), 'Konto gelöscht') || ')'
                            else coalesce(nullif(x.autor_email, ''), 'Kunde') end,
           'text', x.text, 'erstellt', x.erstellt,
           'neu', case when v_rolle = 'kunde' then x.von_solarmaa and x.gelesen_kunde_am is null
                       else not x.von_solarmaa and x.gelesen_solarmaa_am is null end)
         order by x.erstellt desc, x.id desc) filter (where x.nr <= p_anzahl), '[]'::jsonb),
         count(*) > p_anzahl
    into v, v_mehr
    from (select y.*, row_number() over (order by y.erstellt desc, y.id desc) as nr from public.nachrichten y
           where y.anlage_id = p_anlage
             and (p_vor is null or y.erstellt < p_vor or (p_vor_id is not null and y.erstellt = p_vor and y.id < p_vor_id))
           order by y.erstellt desc, y.id desc limit p_anzahl + 1) x;
  return jsonb_build_object('nachrichten', v, 'mehr', coalesce(v_mehr, false));
end;
$$;

-- Nachrichten der Gegenseite als gelesen markieren (für die ganze eigene Seite: alle Kundenkonten der Anlage bzw.
-- Solarmaa). p_bis: nur bis zu dieser Zeit (die neueste angezeigte Nachricht), damit eine eben eingetroffene, noch
-- nicht angezeigte Nachricht neu bleibt; null = alle. Gibt die Zahl der markierten Nachrichten zurück.
create or replace function public.nachrichten_gelesen(p_anlage uuid, p_bis timestamptz default null)
returns int language plpgsql security definer set search_path = public as $$
declare v_rolle text := public.nachricht_rolle(p_anlage); n int;
begin
  if v_rolle = 'kunde' then
    update public.nachrichten set gelesen_kunde_am = now()
     where anlage_id = p_anlage and von_solarmaa and gelesen_kunde_am is null and (p_bis is null or erstellt <= p_bis);
  else
    update public.nachrichten set gelesen_solarmaa_am = now()
     where anlage_id = p_anlage and not von_solarmaa and gelesen_solarmaa_am is null and (p_bis is null or erstellt <= p_bis);
  end if;
  get diagnostics n = row_count;
  return n;
end;
$$;

-- Ungelesene Nachrichten pro Anlage für die Anlagenliste: [ {anlage_id, anzahl} ], nur Anlagen mit mindestens
-- einer. Kunde: Nachrichten von Solarmaa in seinen Anlagen. Solarmaa mit Zwei-Faktor: Nachrichten von Kunden in
-- allen Anlagen. Solarmaa ohne Zwei-Faktor: leer (Entscheid F12: Lesen nur mit Zwei-Faktor).
create or replace function public.nachrichten_ungelesen()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if auth.uid() is null then raise exception 'kein Zugriff' using errcode = '42501'; end if;
  if public.ist_admin() then
    if not public.hat_2fa() then return '[]'::jsonb; end if;
    select coalesce(jsonb_agg(jsonb_build_object('anlage_id', anlage_id, 'anzahl', n) order by anlage_id), '[]'::jsonb) into v
      from (select anlage_id, count(*)::int as n from public.nachrichten
             where not von_solarmaa and gelesen_solarmaa_am is null group by anlage_id) s;
  else
    select coalesce(jsonb_agg(jsonb_build_object('anlage_id', anlage_id, 'anzahl', n) order by anlage_id), '[]'::jsonb) into v
      from (select x.anlage_id, count(*)::int as n from public.nachrichten x
             join public.mitglieder m on m.anlage_id = x.anlage_id and m.user_id = auth.uid()
             where x.von_solarmaa and x.gelesen_kunde_am is null group by x.anlage_id) s;
  end if;
  return v;
end;
$$;

-- Alte 5-Minuten-Werte aufräumen (Tageswerte bleiben). Bei Bedarf als Cron-Job einrichten.
create or replace function public.aufraeumen(p_tage int default 400)
returns void language sql security definer set search_path = public as $$
  delete from public.messwerte where ts < now() - make_interval(days => p_tage);
$$;

-- Ausführrechte: Standard ist «jeder» – zuerst alles entziehen, dann gezielt vergeben.
revoke execute on function public.pi_melden(text, jsonb), public.anlage_anlegen(text, text, numeric),
  public.anlage_token_neu(uuid), public.anlage_loeschen(uuid), public.mitglied_setzen(uuid, text, boolean),
  public.aufraeumen(int), public.ist_admin(), public.darf_anlage(uuid), public.hat_2fa(),
  public.befehl_anlegen(uuid, text, jsonb), public.pi_ergebnis(text, uuid, boolean, text), public.pi_konfig(text, text),
  public.darf_dokument(text, text), public.dokument_recht(),
  public.dokument_anlegen(uuid, text, text, text, text, bigint, boolean), public.dokument_fertig(uuid),
  public.dokument_aendern(uuid, text, text, boolean), public.dokument_loeschen_beginnen(uuid), public.dokument_loeschen(uuid),
  public.zahl(jsonb, text, real, real), public.text_wert(jsonb, text, int), public.live_bereinigen(jsonb),
  public.heute_bereinigen(jsonb)
  from public, anon, authenticated;
-- zahl(), text_wert(), live_bereinigen() und heute_bereinigen() braucht nur pi_melden() (läuft als Eigentümer):
-- für niemanden freigegeben.
grant execute on function public.pi_melden(text, jsonb), public.pi_ergebnis(text, uuid, boolean, text),
  public.pi_konfig(text, text) to anon, authenticated;
grant execute on function public.hat_2fa(), public.befehl_anlegen(uuid, text, jsonb) to authenticated;
grant execute on function public.ist_admin(), public.darf_anlage(uuid), public.anlage_anlegen(text, text, numeric),
  public.anlage_token_neu(uuid), public.anlage_loeschen(uuid), public.mitglied_setzen(uuid, text, boolean)
  to authenticated;
-- Anlagedoku: Die Funktionen prüfen Admin + Zwei-Faktor selbst. darf_dokument() steht in den Regeln auf
-- storage.objects; Regelausdrücke laufen mit den Rechten des Aufrufers, darum braucht jede Rolle, für die eine
-- Regel gilt, das Ausführrecht (auch anon wegen der einschränkenden Regeln). Es liefert nur wahr/falsch für
-- das eigene Konto (für anon immer falsch).
grant execute on function public.darf_dokument(text, text) to anon, authenticated;
grant execute on function public.dokument_anlegen(uuid, text, text, text, text, bigint, boolean),
  public.dokument_fertig(uuid), public.dokument_aendern(uuid, text, text, boolean), public.dokument_loeschen_beginnen(uuid),
  public.dokument_loeschen(uuid) to authenticated;
-- PVGIS: Die Funktionen prüfen die Rechte selbst; pvgis_rechnen() ist für niemanden freigegeben.
revoke execute on function public.pvgis_setzen(uuid, numeric[]), public.pvgis_loeschen(uuid),
  public.pvgis_vergleich(uuid, int), public.pvgis_rechnen(uuid, int, date) from public, anon, authenticated;
grant execute on function public.pvgis_setzen(uuid, numeric[]), public.pvgis_loeschen(uuid),
  public.pvgis_vergleich(uuid, int) to authenticated;
-- Wartung: Die Funktionen prüfen die Rechte selbst; die Hilfsfunktionen sind für niemanden freigegeben.
revoke execute on function public.wartung_faellig_am(date, int), public.wartung_status(date, date, int), public.wartung_heute(),
  public.wartung_text_ok(text), public.wartung_liste(uuid), public.wartung_setzen(uuid, uuid, text, int, date, boolean),
  public.wartung_loeschen(uuid), public.wartung_erledigt(uuid, date, text), public.wartung_verlauf(uuid), public.wartung_faellig(int)
  from public, anon, authenticated;
grant execute on function public.wartung_liste(uuid), public.wartung_setzen(uuid, uuid, text, int, date, boolean),
  public.wartung_loeschen(uuid), public.wartung_erledigt(uuid, date, text), public.wartung_verlauf(uuid), public.wartung_faellig(int)
  to authenticated;
-- Nachrichten: Die Funktionen prüfen die Rechte selbst; nachricht_text() und nachricht_rolle() sind für niemanden
-- freigegeben. anon erhält nichts.
revoke execute on function public.nachricht_text(text), public.nachricht_rolle(uuid), public.nachricht_senden(uuid, text),
  public.nachrichten_liste(uuid, timestamptz, int, uuid), public.nachrichten_gelesen(uuid, timestamptz), public.nachrichten_ungelesen()
  from public, anon, authenticated;
grant execute on function public.nachricht_senden(uuid, text), public.nachrichten_liste(uuid, timestamptz, int, uuid),
  public.nachrichten_gelesen(uuid, timestamptz), public.nachrichten_ungelesen() to authenticated;

-- ---------------------------------------------------------------- Anlagedoku: Storage-Bucket und Regeln
-- Privater Bucket; Grenze und Typen setzt Supabase Storage beim Hochladen durch. Jedes Einspielen setzt
-- die Werte zurück, falls sie im Dashboard geändert wurden. (Am echten Projekt ungeprüft: Einfügen in
-- storage.buckets und Regeln auf storage.objects als Rolle postgres.)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('anlagedoku', 'anlagedoku', false, 20971520, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Erlaubende Regeln: nur angemeldete Konten, nur dieser Bucket. Keine update-Regel (eine fertige Datei
-- lässt sich über die normale Schnittstelle nicht überschreiben; Restrisiko signierte Upload-Links, siehe
-- docs/13-portal.md). Keine erlaubende Regel für anon.
drop policy if exists anlagedoku_lesen on storage.objects;
create policy anlagedoku_lesen on storage.objects for select to authenticated
  using (bucket_id = 'anlagedoku' and public.darf_dokument(name, 'lesen'));
drop policy if exists anlagedoku_hochladen on storage.objects;
create policy anlagedoku_hochladen on storage.objects for insert to authenticated
  with check (bucket_id = 'anlagedoku' and public.darf_dokument(name, 'hochladen'));
drop policy if exists anlagedoku_loeschen on storage.objects;
create policy anlagedoku_loeschen on storage.objects for delete to authenticated
  using (bucket_id = 'anlagedoku' and public.darf_dokument(name, 'loeschen'));
-- Einschränkende Regeln (werden mit UND verknüpft, gelten für alle Rollen): Für Dateien in «anlagedoku»
-- gilt immer zusätzlich darf_dokument(), auch wenn später jemand eine weiter gefasste erlaubende Regel auf
-- storage.objects anlegt. Ändern ist nie erlaubt. Andere Buckets sind davon nicht betroffen.
drop policy if exists anlagedoku_schranke_lesen on storage.objects;
create policy anlagedoku_schranke_lesen on storage.objects as restrictive for select to public
  using (bucket_id is distinct from 'anlagedoku' or public.darf_dokument(name, 'lesen'));
drop policy if exists anlagedoku_schranke_hochladen on storage.objects;
create policy anlagedoku_schranke_hochladen on storage.objects as restrictive for insert to public
  with check (bucket_id is distinct from 'anlagedoku' or public.darf_dokument(name, 'hochladen'));
drop policy if exists anlagedoku_schranke_aendern on storage.objects;
create policy anlagedoku_schranke_aendern on storage.objects as restrictive for update to public
  using (bucket_id is distinct from 'anlagedoku') with check (bucket_id is distinct from 'anlagedoku');
drop policy if exists anlagedoku_schranke_loeschen on storage.objects;
create policy anlagedoku_schranke_loeschen on storage.objects as restrictive for delete to public
  using (bucket_id is distinct from 'anlagedoku' or public.darf_dokument(name, 'loeschen'));

-- ---------------------------------------------------------------- Update-Pakete: Storage-Bucket und Regeln (E9)
-- Öffentlich lesbar (Download ohne Anmeldung über /storage/v1/object/public/pi-pakete/…). Grenze 20 MB pro
-- Datei (ein Paket hat heute rund 0,3 MB). Kein Typfilter: Welchen Typ der Browser beim Hochladen von
-- .tar.gz und .txt meldet, ist ungeprüft; ein falscher Filter würde nur das Hochladen verhindern, die
-- Sicherheit kommt von der Signatur. Jedes Einspielen setzt die Werte zurück. (Am echten Projekt
-- ungeprüft: Hochladen über das Dashboard trotz der einschränkenden Regeln, es nutzt die Dienstrolle.)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('pi-pakete', 'pi-pakete', true, 20971520, null)
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
-- Keine erlaubende Regel. Einschränkende Regeln für alle Rollen: in «pi-pakete» nie hochladen, ändern, löschen.
drop policy if exists pakete_schranke_hochladen on storage.objects;
create policy pakete_schranke_hochladen on storage.objects as restrictive for insert to public
  with check (bucket_id is distinct from 'pi-pakete');
drop policy if exists pakete_schranke_aendern on storage.objects;
create policy pakete_schranke_aendern on storage.objects as restrictive for update to public
  using (bucket_id is distinct from 'pi-pakete') with check (bucket_id is distinct from 'pi-pakete');
drop policy if exists pakete_schranke_loeschen on storage.objects;
create policy pakete_schranke_loeschen on storage.objects as restrictive for delete to public
  using (bucket_id is distinct from 'pi-pakete');
