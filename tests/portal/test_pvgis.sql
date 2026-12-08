-- Stufe 4, Teil 2: Ertrag gegen Planung (PVGIS). Rechte auf Tabelle und Funktionen, Prüfung der Werte,
-- Rechnung pro Monat (Jahreswechsel, Schaltjahr, Lücken, vor der Anbindung, laufender Monat).
-- Läuft auf neuen und hochgezogenen Datenbanken, auch mehrmals (räumt am Ende auf).
\set chef  '00000000-0000-0000-0000-000000000001'
\set kunde '00000000-0000-0000-0000-000000000002'
\set fremd '00000000-0000-0000-0000-000000000003'
\set werte '{100,200,300,400,500,600,700,800,900,1000,1100,1200}'
insert into public.admins (user_id) values (:'chef') on conflict do nothing;

select t.gleich('pvgis_erwartung hat RLS', (select relrowsecurity from pg_class where oid = 'public.pvgis_erwartung'::regclass), true);

select t.als(:'chef', 'aal2');
select (public.anlage_anlegen('PVGIS Kunde') ->> 'id') as p_id \gset
select (public.anlage_anlegen('PVGIS ohne Werte') ->> 'id') as q_id \gset
select public.mitglied_setzen(:'p_id'::uuid, 'kunde@example.ch');
reset role;

-- ---------------------------------------------------------------- Schreiben: nur Solarmaa mit Zwei-Faktor
select t.als(:'kunde', 'aal2');
select t.scheitert('Kunde (auch mit Zwei-Faktor) kann keine Werte setzen', format($$select public.pvgis_setzen(%L, %L)$$, :'p_id', :'werte'), '42501');
select t.scheitert('Kunde kann keine Werte löschen', format($$select public.pvgis_loeschen(%L)$$, :'p_id'), '42501');
select t.scheitert('Kunde kann nicht direkt einfügen', format($$insert into public.pvgis_erwartung (anlage_id, kwh) values (%L, %L)$$, :'p_id', :'werte'), '42501');
select t.als(:'chef', 'aal1');
select t.scheitert('Solarmaa ohne Zwei-Faktor kann keine Werte setzen', format($$select public.pvgis_setzen(%L, %L)$$, :'p_id', :'werte'), '42501');
select t.scheitert('Solarmaa ohne Zwei-Faktor kann keine Werte löschen', format($$select public.pvgis_loeschen(%L)$$, :'p_id'), '42501');
select t.als(:'chef', 'aal2');
select t.scheitert('Solarmaa kann nicht direkt einfügen (nur über die Funktion)', format($$insert into public.pvgis_erwartung (anlage_id, kwh) values (%L, %L)$$, :'p_id', :'werte'), '42501');
select t.scheitert('11 Werte abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,8,9,10,11}')$$, :'p_id'), '22023');
select t.scheitert('13 Werte abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,8,9,10,11,12,13}')$$, :'p_id'), '22023');
select t.scheitert('leere Liste abgelehnt', format($$select public.pvgis_setzen(%L, '{}')$$, :'p_id'), '22023');
select t.scheitert('null abgelehnt', format($$select public.pvgis_setzen(%L, null)$$, :'p_id'), '22023');
select t.scheitert('negativer Wert abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,-6,7,8,9,10,11,12}')$$, :'p_id'), '22023');
select t.scheitert('Wert über 10 GWh abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,8,9,10,11,10000000.1}')$$, :'p_id'), '22023');
select t.scheitert('fehlender Wert (null) abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,NULL,9,10,11,12}')$$, :'p_id'), '22023');
select t.scheitert('NaN abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,NaN,9,10,11,12}')$$, :'p_id'), '22023');
select t.scheitert('Text abgelehnt', format($$select public.pvgis_setzen(%L, '{1,2,3,4,5,6,7,acht,9,10,11,12}')$$, :'p_id'), '22P02');
select t.scheitert('zweidimensionale Liste abgelehnt', format($$select public.pvgis_setzen(%L, '{{1,2,3,4,5,6},{7,8,9,10,11,12}}')$$, :'p_id'), '22023');
select t.scheitert('unbekannte Anlage', $$select public.pvgis_setzen('00000000-0000-0000-0000-00000000abcd', '{1,2,3,4,5,6,7,8,9,10,11,12}')$$, '02000');
reset role;
select t.gleich('nach allen Ablehnungen: nichts gespeichert', (select count(*) from public.pvgis_erwartung where anlage_id in (:'p_id', :'q_id')), 0::bigint);

select t.als(:'chef', 'aal2');
select public.pvgis_setzen(:'p_id'::uuid, '[0:11]={1,2,3,4,5,6,7,8,9,10,11,12}');
reset role;
select t.gleich('Liste mit anderem Startindex wird ab 1 gespeichert', (select kwh[1] || '/' || kwh[12] || '/' || array_lower(kwh, 1) from public.pvgis_erwartung where anlage_id = :'p_id'), '1/12/1'::text);
select t.als(:'chef', 'aal2');
select public.pvgis_setzen(:'p_id'::uuid, :'werte');
select public.pvgis_setzen(:'p_id'::uuid, '{0,0,0,0,0,0,0,0,0,0,0,10000000}');
select public.pvgis_setzen(:'p_id'::uuid, '{3100,2900,3100,3000,3100,3000,3100,3100,3000,3100,3000,3100.5}');
reset role;
select t.gleich('Werte ersetzt, Grenzen 0 und 10 GWh, Dezimalstellen erhalten',
                (select kwh::text || '/' || geaendert_von from public.pvgis_erwartung where anlage_id = :'p_id'),
                '{3100,2900,3100,3000,3100,3000,3100,3100,3000,3100,3000,3100.5}/chef@solarmaa.ch'::text);
select t.scheitert('Prüfung in der Tabelle selbst: 11 Werte', format($$insert into public.pvgis_erwartung (anlage_id, kwh) values (%L, '{1,2,3,4,5,6,7,8,9,10,11}')$$, :'q_id'), '23514');
select t.scheitert('Prüfung in der Tabelle selbst: null-Wert', format($$insert into public.pvgis_erwartung (anlage_id, kwh) values (%L, '{1,2,3,4,5,6,7,8,9,10,11,null}')$$, :'q_id'), '23514');

-- ---------------------------------------------------------------- Lesen
select t.als(:'kunde');
select t.gleich('Kunde liest die Werte seiner Anlage', (select kwh[12] from public.pvgis_erwartung where anlage_id = :'p_id'), 3100.5::numeric);
select t.scheitert('Kunde kann geaendert_von nicht lesen', 'select geaendert_von from public.pvgis_erwartung', '42501');
select t.scheitert('Kunde kann nicht ändern', 'update public.pvgis_erwartung set kwh = kwh', '42501');
select t.scheitert('Kunde kann nicht löschen', 'delete from public.pvgis_erwartung', '42501');
select t.scheitert('Kunde kann pvgis_rechnen() nicht aufrufen', format($$select public.pvgis_rechnen(%L, 2027, '2028-01-01')$$, :'p_id'), '42501');
select t.gleich('Kunde: Vergleich seiner Anlage, 12 Monate, heute in Europe/Zurich',
                (select jsonb_array_length(v -> 'monate') || '/' || (v ->> 'heute') || '/' || (v ->> 'erwartung')
                   from (select public.pvgis_vergleich(:'p_id'::uuid, extract(year from now() at time zone 'Europe/Zurich')::int) v) x),
                '12/' || to_char(now() at time zone 'Europe/Zurich', 'YYYY-MM-DD') || '/true');
select t.scheitert('Kunde: Vergleich einer fremden Anlage', format($$select public.pvgis_vergleich(%L, 2026)$$, :'q_id'), '42501');
select t.scheitert('Kunde: Jahr 1999 abgelehnt', format($$select public.pvgis_vergleich(%L, 1999)$$, :'p_id'), '22023');
select t.scheitert('Kunde: Jahr in zwei Jahren abgelehnt', format($$select public.pvgis_vergleich(%L, %s)$$, :'p_id', extract(year from now())::int + 2), '22023');
select t.als(:'fremd');
select t.gleich('Konto ohne Anlage sieht keine Werte', (select count(*) from public.pvgis_erwartung), 0::bigint);
select t.scheitert('Konto ohne Anlage: kein Vergleich', format($$select public.pvgis_vergleich(%L, 2026)$$, :'p_id'), '42501');
select t.als('');
select t.scheitert('nicht angemeldet: Tabelle nicht lesbar', 'select kwh from public.pvgis_erwartung', '42501');
select t.scheitert('nicht angemeldet: kein Vergleich', format($$select public.pvgis_vergleich(%L, 2026)$$, :'p_id'), '42501');
select t.scheitert('nicht angemeldet: kein Setzen', format($$select public.pvgis_setzen(%L, %L)$$, :'p_id', :'werte'), '42501');
select t.als(:'chef', 'aal1');
select t.gleich('Solarmaa liest ohne Zwei-Faktor (wie die Anlage selbst)', (select count(*) from public.pvgis_erwartung where anlage_id = :'p_id'), 1::bigint);
select t.gleich('Solarmaa: Anlage ohne Werte liefert erwartung = false, alle Erwartungen null',
                (select (v ->> 'erwartung') || '/' || (select count(*) from jsonb_array_elements(v -> 'monate') e where e -> 'erwartet_kwh' <> 'null'::jsonb)
                   from (select public.pvgis_vergleich(:'q_id'::uuid, 2026) v) x), 'false/0'::text);
select t.scheitert('Solarmaa kann geaendert_von nicht per REST lesen', 'select geaendert_von from public.pvgis_erwartung', '42501');
reset role;

-- ---------------------------------------------------------------- Rechnung (pvgis_rechnen mit festem «heute»)
-- Anbindung am 15.11.2027, jeden Tag 10 kWh bis 10.03.2028 (heute, zählt nicht), im Januar 2028 Lücke vom 21. bis 31.
-- Am 31.12.2027 20 kWh, am 01.01.2028 30 kWh (Jahreswechsel). Februar 2028 hat 29 Tage.
insert into public.tageswerte (anlage_id, tag, pv_wh)
select :'p_id', d::date, case d::date when '2027-12-31' then 20000 when '2028-01-01' then 30000 else 10000 end
  from generate_series('2027-11-15'::date, '2028-03-10'::date, interval '1 day') d
 where not (d::date between '2028-01-21' and '2028-01-31');
create temp table r as select
  public.pvgis_rechnen(:'p_id'::uuid, 2027, '2028-03-10') as j27,
  public.pvgis_rechnen(:'p_id'::uuid, 2028, '2028-03-10') as j28,
  public.pvgis_rechnen(:'p_id'::uuid, 2026, '2028-03-10') as j26,
  public.pvgis_rechnen(:'p_id'::uuid, 2028, '2028-03-01') as j28m1,
  public.pvgis_rechnen(:'q_id'::uuid, 2028, '2028-03-10') as leer;
-- ein Monat als [erwartet, ist, mit Daten, im Monat, gesamt, seit Anbindung]
create function pg_temp.mon(j jsonb, m int) returns jsonb language sql as $$
  select jsonb_build_array(e -> 'erwartet_kwh', e -> 'ist_kwh', e -> 'tage_mit_daten', e -> 'tage_im_monat', e -> 'tage_gesamt', e -> 'tage_seit_anbindung')
    from jsonb_array_elements(j -> 'monate') e where (e ->> 'monat')::int = m
$$;
select t.gleich('erstes Datum mit Daten', (select j28 ->> 'erste_daten' from r), '2027-11-15'::text);
select t.gleich('Kopf: Jahr, heute, Erwartung vorhanden', (select (j28 ->> 'jahr') || '/' || (j28 ->> 'heute') || '/' || (j28 ->> 'erwartung') from r), '2028/2028-03-10/true'::text);
select t.gleich('2027: Oktober vor der Anbindung: keine Daten, 0 Tage seit Anbindung', (select pg_temp.mon(j27, 10) from r), '[3100, null, 0, 31, 31, 0]'::jsonb);
select t.gleich('2027: November ab Anbindung am 15.', (select pg_temp.mon(j27, 11) from r), '[3000, 160.000, 16, 30, 30, 16]'::jsonb);
select t.gleich('Jahreswechsel: 31.12. zählt zum Dezember 2027', (select pg_temp.mon(j27, 12) from r), '[3100.5, 320.000, 31, 31, 31, 31]'::jsonb);
select t.gleich('Jahreswechsel: 01.01. zählt zum Januar 2028, Lücke vom 21. bis 31.', (select pg_temp.mon(j28, 1) from r), '[3100, 220.000, 20, 31, 31, 31]'::jsonb);
select t.gleich('Februar im Schaltjahr: 29 Tage', (select pg_temp.mon(j28, 2) from r), '[2900, 290.000, 29, 29, 29, 29]'::jsonb);
select t.gleich('laufender Monat: bis gestern (9 Tage), heute zählt nicht', (select pg_temp.mon(j28, 3) from r), '[3100, 90.000, 9, 9, 31, 9]'::jsonb);
select t.gleich('künftiger Monat: keine Tage, kein Ist', (select pg_temp.mon(j28, 4) from r), '[3000, null, 0, 0, 30, 0]'::jsonb);
select t.gleich('am 1. des Monats: laufender Monat noch ohne Tage, Vormonat ganz', (select pg_temp.mon(j28m1, 3) || pg_temp.mon(j28m1, 2) from r), '[3100, null, 0, 0, 31, 0, 2900, 290.000, 29, 29, 29, 29]'::jsonb);
select t.gleich('Jahr vor der Anbindung: nirgends Daten, nirgends Tage seit Anbindung',
                (select count(*) from r, jsonb_array_elements(j26 -> 'monate') e where e -> 'ist_kwh' <> 'null'::jsonb or (e ->> 'tage_seit_anbindung')::int > 0 or (e ->> 'tage_mit_daten')::int > 0), 0::bigint);
select t.gleich('Jahr vor der Anbindung: Erwartung trotzdem dabei', (select pg_temp.mon(j26, 6) from r), '[3000, null, 0, 30, 30, 0]'::jsonb);
select t.gleich('Anlage ohne Daten und ohne Werte: erste_daten null, alles leer',
                (select (leer -> 'erste_daten')::text || '/' || (leer ->> 'erwartung') || '/' || pg_temp.mon(leer, 1)::text from r), 'null/false/[null, null, 0, 31, 31, 0]'::text);
-- Datum einer falsch gehenden Pi-Uhr in der Zukunft verschiebt die Anbindung nicht
insert into public.tageswerte (anlage_id, tag, pv_wh) values (:'q_id', '2030-01-01', 5000);
select t.gleich('Tag in der Zukunft zählt nicht als Anbindung', (select public.pvgis_rechnen(:'q_id'::uuid, 2028, '2028-03-10') -> 'erste_daten'), 'null'::jsonb);
drop table r;

-- ---------------------------------------------------------------- Löschen
select t.als(:'chef', 'aal2');
select public.pvgis_loeschen(:'p_id'::uuid);
select t.gleich('Solarmaa mit Zwei-Faktor löscht die Werte', (select count(*) from public.pvgis_erwartung where anlage_id = :'p_id'), 0::bigint);
select public.pvgis_setzen(:'p_id'::uuid, :'werte');
select public.anlage_loeschen(:'p_id'::uuid);
reset role;
select t.gleich('Anlage gelöscht: Werte mitgelöscht', (select count(*) from public.pvgis_erwartung where anlage_id = :'p_id'), 0::bigint);

-- Aufräumen
delete from public.anlagen where id in (:'p_id', :'q_id');
