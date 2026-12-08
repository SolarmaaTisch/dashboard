-- Stufe 4, Teil 3: Wartung. Rechte auf Tabellen und Funktionen, Prüfung der Eingaben, Fälligkeit
-- (Monatsende, Schaltjahr, ohne Datum, Grenzen bald/überfällig), «erledigt» mit Verlauf.
-- Läuft auf neuen und hochgezogenen Datenbanken, auch mehrmals (räumt am Ende auf).
\set chef  '00000000-0000-0000-0000-000000000001'
\set kunde '00000000-0000-0000-0000-000000000002'
\set fremd '00000000-0000-0000-0000-000000000003'
insert into public.admins (user_id) values (:'chef') on conflict do nothing;
select to_char((now() at time zone 'Europe/Zurich')::date, 'YYYY-MM-DD') as heute \gset

select t.gleich('wartung_arbeiten hat RLS', (select relrowsecurity from pg_class where oid = 'public.wartung_arbeiten'::regclass), true);
select t.gleich('wartung_verlauf hat RLS', (select relrowsecurity from pg_class where oid = 'public.wartung_verlauf'::regclass), true);
select t.gleich('keine Regel auf den Wartungstabellen (nur Funktionen)',
                (select count(*) from pg_policies where tablename in ('wartung_arbeiten', 'wartung_verlauf')), 0::bigint);
select t.gleich('Funktionen setzen search_path (security definer)',
                (select count(*) from pg_proc where proname like 'wartung\_%' and prosecdef and proconfig is null), 0::bigint);
select t.gleich('Hilfsfunktionen für niemanden freigegeben',
                (select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['public.wartung_faellig_am(date, int)', 'public.wartung_status(date, date, int)', 'public.wartung_heute()', 'public.wartung_text_ok(text)']) f
                  where has_function_privilege(r, f, 'execute')), 0::bigint);

select t.als(:'chef', 'aal2');
select (public.anlage_anlegen('Wartung Kunde') ->> 'id') as w_id \gset
select (public.anlage_anlegen('Wartung zweite') ->> 'id') as z_id \gset
select (public.anlage_anlegen('Wartung fremd') ->> 'id') as f_id \gset
select public.mitglied_setzen(:'w_id'::uuid, 'kunde@example.ch');
select public.mitglied_setzen(:'z_id'::uuid, 'kunde@example.ch');
reset role;

-- ---------------------------------------------------------------- Schreiben: nur Solarmaa mit Zwei-Faktor
select t.als(:'kunde', 'aal2');
select t.scheitert('Kunde (auch mit Zwei-Faktor) kann keine Arbeit anlegen', format($$select public.wartung_setzen(null, %L, 'Reinigung', 12, null, true)$$, :'w_id'), '42501');
select t.scheitert('Kunde kann nicht direkt einfügen', format($$insert into public.wartung_arbeiten (anlage_id, name, intervall_monate) values (%L, 'x', 1)$$, :'w_id'), '42501');
select t.scheitert('Kunde kann die Tabelle nicht lesen', 'select name from public.wartung_arbeiten', '42501');
select t.scheitert('Kunde kann den Verlauf nicht lesen', 'select bemerkung from public.wartung_verlauf', '42501');
select t.scheitert('Kunde kann wartung_faellig() nicht aufrufen', 'select public.wartung_faellig()', '42501');
select t.als(:'chef', 'aal1');
select t.scheitert('Solarmaa ohne Zwei-Faktor kann keine Arbeit anlegen', format($$select public.wartung_setzen(null, %L, 'Reinigung', 12, null, true)$$, :'w_id'), '42501');
select t.scheitert('Solarmaa kann die Tabelle nicht direkt lesen', 'select name from public.wartung_arbeiten', '42501');
select t.als('');
select t.scheitert('nicht angemeldet: kein Anlegen', format($$select public.wartung_setzen(null, %L, 'Reinigung', 12, null, true)$$, :'w_id'), '42501');
select t.scheitert('nicht angemeldet: keine Liste', format($$select public.wartung_liste(%L)$$, :'w_id'), '42501');
select t.scheitert('nicht angemeldet: keine Fälligkeiten', 'select public.wartung_faellig()', '42501');
select t.scheitert('nicht angemeldet: Tabelle gesperrt', 'select name from public.wartung_arbeiten', '42501');

select t.als(:'chef', 'aal2');
select t.scheitert('leerer Name abgelehnt', format($$select public.wartung_setzen(null, %L, '   ', 12, null, true)$$, :'w_id'), '22023');
select t.scheitert('Name mit 81 Zeichen abgelehnt', format($$select public.wartung_setzen(null, %L, repeat('x', 81), 12, null, true)$$, :'w_id'), '22023');
select t.scheitert('Name mit Zeilenumbruch abgelehnt', format($$select public.wartung_setzen(null, %L, E'Rei\nnigung', 12, null, true)$$, :'w_id'), '22023');
select t.scheitert('Name mit Richtungszeichen abgelehnt', format($$select public.wartung_setzen(null, %L, E'Rei‮nigung', 12, null, true)$$, :'w_id'), '22023');
select t.scheitert('Intervall 0 abgelehnt', format($$select public.wartung_setzen(null, %L, 'Reinigung', 0, null, true)$$, :'w_id'), '22023');
select t.scheitert('Intervall 121 abgelehnt', format($$select public.wartung_setzen(null, %L, 'Reinigung', 121, null, true)$$, :'w_id'), '22023');
select t.scheitert('Intervall null abgelehnt', format($$select public.wartung_setzen(null, %L, 'Reinigung', null, null, true)$$, :'w_id'), '22023');
select t.scheitert('letztes Datum in der Zukunft abgelehnt', format($$select public.wartung_setzen(null, %L, 'Reinigung', 12, %L::date + 1, true)$$, :'w_id', :'heute'), '22023');
select t.scheitert('letztes Datum vor 2000 abgelehnt', format($$select public.wartung_setzen(null, %L, 'Reinigung', 12, '1999-12-31', true)$$, :'w_id'), '22023');
select t.scheitert('unbekannte Anlage', $$select public.wartung_setzen(null, '00000000-0000-0000-0000-00000000abcd', 'Reinigung', 12, null, true)$$, '02000');
reset role;
select t.gleich('nach allen Ablehnungen: nichts gespeichert', (select count(*) from public.wartung_arbeiten where anlage_id in (:'w_id', :'z_id', :'f_id')), 0::bigint);
select t.scheitert('Prüfung in der Tabelle selbst: Intervall 0', format($$insert into public.wartung_arbeiten (anlage_id, name, intervall_monate) values (%L, 'x', 0)$$, :'w_id'), '23514');
select t.scheitert('Prüfung in der Tabelle selbst: Steuerzeichen im Namen', format($$insert into public.wartung_arbeiten (anlage_id, name, intervall_monate) values (%L, E'a\tb', 1)$$, :'w_id'), '23514');
select t.scheitert('Prüfung in der Tabelle selbst: Bemerkung über 500 Zeichen', format($$insert into public.wartung_verlauf (arbeit_id, anlage_id, datum, bemerkung) values (gen_random_uuid(), %L, '2026-01-01', repeat('x', 501))$$, :'w_id'), '23514');

-- ---------------------------------------------------------------- Anlegen und Fälligkeit
select t.als(:'chef', 'aal2');
select public.wartung_setzen(null, :'w_id'::uuid, '  Monatsende  ', 1, '2026-01-31', true) as a_monat \gset
select public.wartung_setzen(null, :'w_id'::uuid, 'Schaltjahr', 12, '2024-02-29', true) as a_schalt \gset
select public.wartung_setzen(null, :'w_id'::uuid, 'Ohne Datum', 24, null, null) as a_ohne \gset
-- Intern: fällig in 59 bis 62 Tagen. Bald: (heute - 1 Monat + 15 Tage) + 1 Monat = in 12 bis 18 Tagen, an jedem Tag des Jahres.
select public.wartung_setzen(null, :'w_id'::uuid, 'Intern', 2, :'heute'::date, false) as a_intern \gset
select public.wartung_setzen(null, :'w_id'::uuid, 'Bald', 1, (:'heute'::date - interval '1 month' + interval '15 days')::date, true) as a_bald \gset
select public.wartung_setzen(null, :'z_id'::uuid, 'Zweite Anlage', 12, (:'heute'::date - interval '13 months')::date, true) as a_zweit \gset
select public.wartung_setzen(null, :'f_id'::uuid, 'Fremde Anlage', 12, null, true) as a_fremd \gset
reset role;
-- Fälligkeit und Status mit festem «heute» (Hilfsfunktionen, nur als Eigentümer aufrufbar)
select t.gleich('31.01. + 1 Monat = 28.02. (kein Schaltjahr)', public.wartung_faellig_am('2027-01-31', 1), '2027-02-28'::date);
select t.gleich('31.01. + 1 Monat = 29.02. (Schaltjahr)', public.wartung_faellig_am('2028-01-31', 1), '2028-02-29'::date);
select t.gleich('29.02. + 12 Monate = 28.02.', public.wartung_faellig_am('2028-02-29', 12), '2029-02-28'::date);
select t.gleich('31.08. + 6 Monate = 28.02.', public.wartung_faellig_am('2026-08-31', 6), '2027-02-28'::date);
select t.gleich('15.03. + 120 Monate = 15.03. zehn Jahre später', public.wartung_faellig_am('2026-03-15', 120), '2036-03-15'::date);
select t.gleich('ohne Datum: kein Fälligkeitsdatum', public.wartung_faellig_am(null, 12), null::date);
select t.gleich('Status: fällig gestern = überfällig', public.wartung_status('2027-03-09', '2027-03-10', 30), 'ueberfaellig'::text);
select t.gleich('Status: fällig heute = bald', public.wartung_status('2027-03-10', '2027-03-10', 30), 'bald'::text);
select t.gleich('Status: fällig in 30 Tagen = bald', public.wartung_status('2027-04-09', '2027-03-10', 30), 'bald'::text);
select t.gleich('Status: fällig in 31 Tagen = ok', public.wartung_status('2027-04-10', '2027-03-10', 30), 'ok'::text);
select t.gleich('Status: ohne Datum', public.wartung_status(null, '2027-03-10', 30), 'ohne_datum'::text);

select t.gleich('Name getrimmt gespeichert, Sichtbarkeit null = sichtbar',
                (select (select name from public.wartung_arbeiten where id = :'a_monat') || '/' || (select sichtbar_kunde from public.wartung_arbeiten where id = :'a_ohne')), 'Monatsende/true'::text);

-- Liste für Solarmaa ohne Zwei-Faktor: interne Arbeiten verborgen, nur der Hinweis, dass es sie gibt
select t.als(:'chef', 'aal1');
select t.gleich('Solarmaa ohne Zwei-Faktor: 4 Arbeiten ohne «nur Solarmaa», intern_verborgen = true',
                (select string_agg(e ->> 'name', ',' order by e ->> 'name') || '/' || (j ->> 'intern_verborgen')
                   from (select public.wartung_liste(:'w_id'::uuid) j) x, jsonb_array_elements(j -> 'arbeiten') e group by j),
                'Bald,Monatsende,Ohne Datum,Schaltjahr/true'::text);
select t.gleich('Solarmaa ohne Zwei-Faktor, Anlage ohne interne Arbeit: intern_verborgen = false',
                public.wartung_liste(:'z_id'::uuid) ->> 'intern_verborgen', 'false'::text);
-- Liste für Solarmaa mit Zwei-Faktor: alle Arbeiten der Anlage
select t.als(:'chef', 'aal2');
create temp table l as select public.wartung_liste(:'w_id'::uuid) as j;
create function pg_temp.arb(j jsonb, n text) returns jsonb language sql as $$
  select e from jsonb_array_elements(j -> 'arbeiten') e where e ->> 'name' = n
$$;
select t.gleich('Liste: heute in Europe/Zurich', (select j ->> 'heute' from l), :'heute'::text);
select t.gleich('Solarmaa mit Zwei-Faktor sieht alle 5 Arbeiten (auch «nur Solarmaa»), intern_verborgen = false',
                (select jsonb_array_length(j -> 'arbeiten') || '/' || (j ->> 'intern_verborgen') from l), '5/false'::text);
select t.gleich('Monatsende: 31.01. + 1 Monat, überfällig',
                (select (e ->> 'faellig_am') || '/' || (e ->> 'status') from l, pg_temp.arb(j, 'Monatsende') e), '2026-02-28/ueberfaellig'::text);
select t.gleich('Schaltjahr: 29.02.2024 + 12 Monate = 28.02.2025, überfällig',
                (select (e ->> 'faellig_am') || '/' || (e ->> 'status') from l, pg_temp.arb(j, 'Schaltjahr') e), '2025-02-28/ueberfaellig'::text);
select t.gleich('ohne Datum: Status ohne_datum, fällig am null',
                (select (e ->> 'status') || '/' || coalesce(e ->> 'faellig_am', 'null') || '/' || coalesce(e ->> 'letztes_datum', 'null') from l, pg_temp.arb(j, 'Ohne Datum') e), 'ohne_datum/null/null'::text);
select t.gleich('fällig in rund 60 Tagen: ok, «nur Solarmaa» als sichtbar_kunde = false',
                (select (e ->> 'status') || '/' || (e ->> 'sichtbar_kunde') from l, pg_temp.arb(j, 'Intern') e), 'ok/false'::text);
select t.gleich('fällig in 12 bis 18 Tagen: bald', (select e ->> 'status' from l, pg_temp.arb(j, 'Bald') e), 'bald'::text);
select t.gleich('Reihenfolge: ohne Datum zuerst, dann nach Fälligkeit',
                (select string_agg(e ->> 'name', ',' order by i) from l, jsonb_array_elements(j -> 'arbeiten') with ordinality x(e, i)),
                'Ohne Datum,Schaltjahr,Monatsende,Bald,Intern'::text);
select t.gleich('Liste ohne Bemerkung und ohne Person',
                (select count(*) from l, jsonb_array_elements(j -> 'arbeiten') e where e ? 'bemerkung' or e ? 'erledigt_von'), 0::bigint);
drop table l;

-- Kunde: nur sichtbare Arbeiten, pro Anlage nur deren Arbeiten
select t.als(:'kunde');
select t.gleich('Kunde sieht 4 sichtbare Arbeiten seiner Anlage (ohne «nur Solarmaa»)',
                (select string_agg(e ->> 'name', ',' order by e ->> 'name') from jsonb_array_elements(public.wartung_liste(:'w_id'::uuid) -> 'arbeiten') e),
                'Bald,Monatsende,Ohne Datum,Schaltjahr'::text);
select t.gleich('Kunde: kein Hinweis auf interne Arbeiten (Schlüssel fehlt)', public.wartung_liste(:'w_id'::uuid) ? 'intern_verborgen', false);
select t.gleich('Kunde mit zwei Anlagen: zweite Anlage zeigt nur ihre Arbeit',
                (select string_agg(e ->> 'name', ',') from jsonb_array_elements(public.wartung_liste(:'z_id'::uuid) -> 'arbeiten') e), 'Zweite Anlage'::text);
select t.scheitert('Kunde: Liste einer fremden Anlage', format($$select public.wartung_liste(%L)$$, :'f_id'), '42501');
select t.scheitert('Kunde: Verlauf nicht lesbar', format($$select public.wartung_verlauf(%L)$$, :'a_monat'), '42501');
select t.scheitert('Kunde: kann nicht erledigen', format($$select public.wartung_erledigt(%L)$$, :'a_monat'), '42501');
select t.scheitert('Kunde: kann nicht löschen', format($$select public.wartung_loeschen(%L)$$, :'a_monat'), '42501');
select t.als(:'fremd', 'aal2');
select t.scheitert('Konto ohne Anlage: keine Liste', format($$select public.wartung_liste(%L)$$, :'w_id'), '42501');
select t.scheitert('Konto ohne Anlage: keine Fälligkeiten', 'select public.wartung_faellig()', '42501');
select t.scheitert('Konto ohne Anlage: kein Erledigt', format($$select public.wartung_erledigt(%L)$$, :'a_monat'), '42501');
select t.als(:'chef', 'aal2');
select t.scheitert('Liste mit leerer Anlage abgelehnt', 'select public.wartung_liste(null)', '42501');

-- ---------------------------------------------------------------- Ändern
select t.scheitert('Ändern: Arbeit nicht in eine andere Anlage verschieben', format($$select public.wartung_setzen(%L, %L, 'Monatsende', 1, '2026-01-31', true)$$, :'a_monat', :'z_id'), '02000');
select t.scheitert('Ändern: unbekannte Arbeit', format($$select public.wartung_setzen('00000000-0000-0000-0000-00000000abcd', %L, 'x', 1, null, true)$$, :'w_id'), '02000');
select t.gleich('Ändern: gleiche id zurück', public.wartung_setzen(:'a_ohne'::uuid, :'w_id'::uuid, 'Anlagecheck', 12, null, false), :'a_ohne'::uuid);
reset role;
select t.gleich('Ändern: Name, Intervall, Sichtbarkeit übernommen, Anlage bleibt',
                (select name || '/' || intervall_monate || '/' || sichtbar_kunde || '/' || (anlage_id = :'w_id') || '/' || (geaendert is not null) from public.wartung_arbeiten where id = :'a_ohne'), 'Anlagecheck/12/false/true/true'::text);
select t.als(:'kunde');
select t.gleich('Kunde: auf «nur Solarmaa» gestellte Arbeit verschwindet',
                (select count(*) from jsonb_array_elements(public.wartung_liste(:'w_id'::uuid) -> 'arbeiten') e where e ->> 'name' = 'Anlagecheck'), 0::bigint);

-- ---------------------------------------------------------------- Erledigt und Verlauf
select t.als(:'chef', 'aal1');
select t.scheitert('Solarmaa ohne Zwei-Faktor kann nicht erledigen', format($$select public.wartung_erledigt(%L)$$, :'a_monat'), '42501');
select t.scheitert('Solarmaa ohne Zwei-Faktor sieht keinen Verlauf', format($$select public.wartung_verlauf(%L)$$, :'a_monat'), '42501');
select t.scheitert('Solarmaa ohne Zwei-Faktor kann nicht löschen', format($$select public.wartung_loeschen(%L)$$, :'a_monat'), '42501');
select t.als(:'chef', 'aal2');
select t.scheitert('Erledigt: Datum in der Zukunft abgelehnt', format($$select public.wartung_erledigt(%L, %L::date + 1, '')$$, :'a_monat', :'heute'), '22023');
select t.scheitert('Erledigt: Datum vor 2000 abgelehnt', format($$select public.wartung_erledigt(%L, '1999-01-01', '')$$, :'a_monat'), '22023');
select t.scheitert('Erledigt: Bemerkung über 500 Zeichen abgelehnt', format($$select public.wartung_erledigt(%L, null, repeat('x', 501))$$, :'a_monat'), '22023');
select t.scheitert('Erledigt: Bemerkung mit Steuerzeichen abgelehnt', format($$select public.wartung_erledigt(%L, null, E'a\u0007b')$$, :'a_monat'), '22023');
select t.scheitert('Erledigt: unbekannte Arbeit', $$select public.wartung_erledigt('00000000-0000-0000-0000-00000000abcd')$$, '02000');
reset role;
select t.gleich('nach den Ablehnungen: kein Verlauf, Datum unverändert',
                (select (select count(*) from public.wartung_verlauf where arbeit_id = :'a_monat') || '/' || (select letztes_datum from public.wartung_arbeiten where id = :'a_monat')), '0/2026-01-31'::text);
select t.als(:'chef', 'aal2');
select public.wartung_erledigt(:'a_monat'::uuid);                                          -- Standard: heute, ohne Bemerkung
select public.wartung_erledigt(:'a_monat'::uuid, '2025-06-01', '  nachgetragen: alter Einsatz  ');
reset role;
select t.gleich('Erledigt ohne Datum: heute; älteres Datum ändert letztes_datum nicht',
                (select letztes_datum from public.wartung_arbeiten where id = :'a_monat'), :'heute'::date);
select t.gleich('Verlauf: beide Einträge, wer erledigt hat ist gespeichert',
                (select count(*) || '/' || min(erledigt_von) from public.wartung_verlauf where arbeit_id = :'a_monat'), '2/chef@solarmaa.ch'::text);
select public.wartung_status((:'heute'::date + interval '1 month')::date, :'heute'::date, 30) as st_monat \gset
select t.als(:'chef', 'aal2');
select t.gleich('Verlauf: neueste zuerst, Bemerkung getrimmt, ohne erledigt_von',
                (select string_agg((e ->> 'datum') || ':' || (e ->> 'bemerkung') || ':' || (e ? 'erledigt_von'), ',' order by i)
                   from jsonb_array_elements(public.wartung_verlauf(:'a_monat'::uuid)) with ordinality x(e, i)),
                :'heute' || '::false,2025-06-01:nachgetragen: alter Einsatz:false');
select t.gleich('nach Erledigt: fällig in einem Monat ab heute',
                (select (e ->> 'status') || '/' || (e ->> 'faellig_am') from jsonb_array_elements(public.wartung_liste(:'w_id'::uuid) -> 'arbeiten') e where e ->> 'name' = 'Monatsende'),
                :'st_monat' || '/' || ((:'heute'::date + interval '1 month')::date)::text);
-- Arbeit ohne Datum: ein älteres Erledigt setzt das Datum (grösser als nichts)
select public.wartung_erledigt(:'a_ohne'::uuid, '2025-03-01', '');
select t.gleich('Erledigt bei Arbeit ohne Datum setzt das Datum', (select e ->> 'letztes_datum' from jsonb_array_elements(public.wartung_liste(:'w_id'::uuid) -> 'arbeiten') e where e ->> 'name' = 'Anlagecheck'), '2025-03-01'::text);
select public.wartung_setzen(:'a_ohne'::uuid, :'w_id'::uuid, 'Anlagecheck', 12, null, false);
select t.gleich('Bearbeiten darf das Datum wieder leeren (Korrektur)', (select e ->> 'status' from jsonb_array_elements(public.wartung_liste(:'w_id'::uuid) -> 'arbeiten') e where e ->> 'name' = 'Anlagecheck'), 'ohne_datum'::text);
select t.gleich('Verlauf einer unbekannten Arbeit: leer', public.wartung_verlauf('00000000-0000-0000-0000-00000000abcd'), '[]'::jsonb);

-- ---------------------------------------------------------------- Löschen
select t.als(:'chef', 'aal2');
select public.wartung_loeschen(:'a_monat'::uuid);
select t.scheitert('Löschen: zweites Mal nicht gefunden', format($$select public.wartung_loeschen(%L)$$, :'a_monat'), '02000');
reset role;
select t.gleich('Löschen entfernt Arbeit und Verlauf',
                (select (select count(*) from public.wartung_arbeiten where id = :'a_monat') + (select count(*) from public.wartung_verlauf where arbeit_id = :'a_monat')), 0::bigint);
-- ---------------------------------------------------------------- Fällige pro Anlage (Anlagenliste)
select t.als(:'chef', 'aal1');
create temp table f as select public.wartung_faellig() as j, public.wartung_faellig(0) as j0, public.wartung_faellig(100) as j100, public.wartung_faellig(365) as j365;
create function pg_temp.an(j jsonb, a text) returns text language sql as $$
  select coalesce((select (e ->> 'anzahl') || '=' || (e ->> 'ueberfaellig') || '+' || (e ->> 'bald') || '+' || (e ->> 'ohne_datum')
                     from jsonb_array_elements(j) e where e ->> 'anlage_id' = a), 'keine')
$$;
-- Anlage w (Monatsende ist gelöscht): Schaltjahr überfällig, Anlagecheck ohne Datum, Bald in 12–18 Tagen, Intern in 59–62 Tagen
select t.gleich('Solarmaa ohne Zwei-Faktor: fällige Arbeiten der Anlage (1 überfällig, 1 bald, 1 ohne Datum)', (select pg_temp.an(j, :'w_id') from f), '3=1+1+1'::text);
select t.gleich('zweite Anlage: 1 überfällig', (select pg_temp.an(j, :'z_id') from f), '1=1+0+0'::text);
select t.gleich('fremde Anlage: 1 ohne Datum', (select pg_temp.an(j, :'f_id') from f), '1=0+0+1'::text);
select t.gleich('Vorlauf 0 Tage: nur Überfälliges und ohne Datum', (select pg_temp.an(j0, :'w_id') from f), '2=1+0+1'::text);
select t.gleich('Vorlauf 100 Tage: auch Intern', (select pg_temp.an(j100, :'w_id') from f), '4=1+2+1'::text);
select t.gleich('Vorlauf 365 Tage erlaubt', (select pg_temp.an(j365, :'z_id') from f), '1=1+0+0'::text);
select t.scheitert('Vorlauf negativ abgelehnt', 'select public.wartung_faellig(-1)', '22023');
select t.scheitert('Vorlauf über 365 abgelehnt', 'select public.wartung_faellig(366)', '22023');
select t.gleich('Antwort ohne Namen und Bemerkungen',
                (select count(*) from f, jsonb_array_elements(j) e where e ? 'name' or e ? 'bemerkung'), 0::bigint);
drop table f;

-- ---------------------------------------------------------------- Anlage löschen
select t.als(:'chef', 'aal2');
select public.wartung_erledigt(:'a_schalt'::uuid, null, 'vor dem Löschen der Anlage');
select public.anlage_loeschen(:'w_id'::uuid);
reset role;
select t.gleich('Anlage gelöscht: Arbeiten und Verlauf mitgelöscht',
                (select (select count(*) from public.wartung_arbeiten where anlage_id = :'w_id') + (select count(*) from public.wartung_verlauf where anlage_id = :'w_id')), 0::bigint);
select t.gleich('andere Anlagen behalten ihre Arbeiten', (select count(*) from public.wartung_arbeiten where anlage_id in (:'z_id', :'f_id')), 2::bigint);

-- Aufräumen
delete from public.anlagen where id in (:'w_id', :'z_id', :'f_id');
