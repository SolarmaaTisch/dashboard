-- Stufe 4, Teil 1: Geräte im Portal. Meldungen echter Pi-Versionen (nutzlast_*.json, siehe README.md) und
-- unsinnige Werte: Die Meldung gelingt immer, gespeichert wird nur Bereinigtes. Läuft auf neuen und
-- hochgezogenen Datenbanken, auch mehrmals (räumt am Ende auf). Braucht HIER (Ordner tests/portal, run.sh setzt ihn).
\set chef  '00000000-0000-0000-0000-000000000001'
\set kunde '00000000-0000-0000-0000-000000000002'
\set fremd '00000000-0000-0000-0000-000000000003'
\set n150 `cat "$HIER/nutzlast_1_5_0.json"`
\set n160 `cat "$HIER/nutzlast_1_6_0.json"`
\set n160g `cat "$HIER/nutzlast_1_6_0_geraete.json"`
insert into public.admins (user_id) values (:'chef') on conflict do nothing;

select t.als(:'chef', 'aal2');
select public.anlage_anlegen('Geraete 1.6.0') as a \gset
select public.anlage_anlegen('Geraete 1.5.0') as b \gset
select public.anlage_anlegen('Geraete mehrere') as c \gset
select public.anlage_anlegen('Geraete Unsinn') as d \gset
select (:'a'::jsonb ->> 'id') as a_id, (:'a'::jsonb ->> 'token') as a_tok,
       (:'b'::jsonb ->> 'id') as b_id, (:'b'::jsonb ->> 'token') as b_tok,
       (:'c'::jsonb ->> 'id') as c_id, (:'c'::jsonb ->> 'token') as c_tok,
       (:'d'::jsonb ->> 'id') as d_id, (:'d'::jsonb ->> 'token') as d_tok \gset
select public.mitglied_setzen(:'a_id'::uuid, 'kunde@example.ch');

-- ---------------------------------------------------------------- Echte Meldungen
select t.als('');
select t.gleich('1.6.0: Meldung gelingt', public.pi_melden(:'a_tok', :'n160'), '{"ok": true, "befehle": []}'::jsonb);
select t.gleich('1.5.0: Meldung gelingt', public.pi_melden(:'b_tok', :'n150'), '{"ok": true, "befehle": []}'::jsonb);
select t.gleich('1.6.0 mit mehreren Verbrauchern: Meldung gelingt', public.pi_melden(:'c_tok', :'n160g'), '{"ok": true, "befehle": []}'::jsonb);
reset role;
select t.gleich('1.6.0: Momentwert bereinigt (nur bekannte Felder, Werte unverändert)',
                (select live from public.anlagen where id = :'a_id'),
                '{"pv_w": 5018.2, "load_w": 5536.3, "grid_w": 0, "battery_w": 518, "soc": 93.8, "soc_geschaetzt": false,
                  "verbraucher": [{"name": "Wallbox (Demo)", "art": "wallbox", "w": 3700, "status": "lädt", "laedt": true}]}'::jsonb);
select t.gleich('1.6.0: Tagessummen bereinigt',
                (select heute from public.anlagen where id = :'a_id'),
                '{"day": "2026-06-15", "pv_wh": 23540.9, "load_wh": 12363.1, "import_wh": 0, "export_wh": 5798.7,
                  "charge_wh": 7482.5, "discharge_wh": 2103.4, "ev_wh": 5580.8}'::jsonb);
select t.gleich('1.6.0: Verlauf mit Auto und Batterie',
                (select jsonb_build_array(pv_w, battery_w, soc, ev_w, n) from public.messwerte where anlage_id = :'a_id'),
                '[5018.2, 518, 93.8, 3700, 1]'::jsonb);
select t.gleich('1.6.0: Tageswerte mit Batterie geladen/entladen und Auto',
                (select jsonb_build_array(tag, pv_wh, charge_wh, discharge_wh, ev_wh) from public.tageswerte where anlage_id = :'a_id'),
                '["2026-06-15", 23540.9, 7482.5, 2103.4, 5580.8]'::jsonb);
select t.gleich('1.6.0: Status, Version und Fernwartung übernommen',
                (select version || '/' || status || '/' || stoerung || '/' || fernwartung || '/' || alarme::text from public.anlagen where id = :'a_id'),
                '1.6.0/fehler/false/false/[]'::text);
select t.gleich('1.5.0 (ohne fernwartung): Werte angekommen, Fernwartung aus',
                (select jsonb_build_array(a.version, a.fernwartung, m.ev_w, w.charge_wh)
                   from public.anlagen a join public.messwerte m on m.anlage_id = a.id join public.tageswerte w on w.anlage_id = a.id
                  where a.id = :'b_id'),
                '["1.5.0", false, 3700, 7482.5]'::jsonb);
select t.gleich('mehrere Verbraucher: Namen, Arten, Status; nur gelesene Felder (ohne sitzung_wh, relais)',
                (select live -> 'verbraucher' from public.anlagen where id = :'c_id'),
                '[{"name": "Wallbox Garage", "art": "wallbox", "w": 3680.5, "status": "lädt", "laedt": true},
                  {"name": "Wallbox Carport", "art": "wallbox", "w": null, "status": "keine Daten", "laedt": null},
                  {"name": "Waermepumpe", "art": "geraet", "w": 0, "status": null, "laedt": null}]'::jsonb);
select t.gleich('mehrere Verbraucher: Auto = Summe der Wallboxen mit Messwert, ohne Batterie null',
                (select jsonb_build_array(ev_w, battery_w, soc) from public.messwerte where anlage_id = :'c_id'),
                '[3680.5, null, null]'::jsonb);

-- Meldung ohne die neuen Felder (wie Pi vor Stufe 4 ohne Wallbox und Batterie): neue Spalten null
select t.als('');
select t.gleich('Meldung ohne Wallbox und Batterie gelingt',
                public.pi_melden(:'d_tok', '{"version":"1.5.0","status":"ok","live":{"pv_w":5000,"load_w":1200,"verbraucher":null},"heute":{"day":"2026-11-11","pv_wh":12000}}') ->> 'ok',
                'true'::text);
reset role;
select t.gleich('ohne Wallbox und Batterie: ev_w, battery_w, soc null',
                (select jsonb_build_array(pv_w, ev_w, battery_w, soc) from public.messwerte where anlage_id = :'d_id'),
                '[5000, null, null, null]'::jsonb);
select t.gleich('ohne Batteriefelder: geladen/entladen null (nicht 0), fehlende Pflichtwerte 0',
                (select jsonb_build_array(pv_wh, load_wh, ev_wh, charge_wh, discharge_wh) from public.tageswerte where anlage_id = :'d_id'),
                '[12000, 0, 0, null, null]'::jsonb);

-- Mittelwert im 5-Minuten-Wert: Auto wie Batterie (fehlender Wert ändert den Mittelwert nicht)
delete from public.messwerte where anlage_id = :'c_id';
select t.als('');
begin;   -- eine Transaktion: alle Meldungen fallen sicher in denselben 5-Minuten-Wert
select public.pi_melden(:'c_tok', '{"live":{"pv_w":100,"verbraucher":[{"name":"W","art":"wallbox","w":1000}]}}');
select public.pi_melden(:'c_tok', '{"live":{"pv_w":100,"verbraucher":[{"name":"W","art":"wallbox","w":3000}]}}');
select public.pi_melden(:'c_tok', '{"live":{"pv_w":100,"verbraucher":[{"name":"W","art":"wallbox","w":null}]}}');
commit;
reset role;
select t.gleich('Auto im 5-Minuten-Wert gemittelt, fehlender Wert zählt nicht',
                (select jsonb_build_array(ev_w, n) from public.messwerte where anlage_id = :'c_id'), '[2000, 3]'::jsonb);

-- ---------------------------------------------------------------- Unsinnige Werte (L2)
select t.als('');
select t.gleich('Text, NaN als Text, 1e30, 1e400, Wahrheitswert statt Zahl: Meldung gelingt',
                public.pi_melden(:'d_tok', '{"version":"x","status":"ok","stoerung":"vielleicht","fernwartung":"ja",
                  "abregelung":"kaputt","alarme":{"text":"kein Array"},
                  "live":{"pv_w":"abc","load_w":"NaN","grid_w":1e30,"battery_w":true,"soc":150,"soc_geschaetzt":"ja","verbraucher":"keine Liste"},
                  "heute":{"day":"2026-12-08","pv_wh":-5,"load_wh":1e400,"import_wh":"1","export_wh":null,"charge_wh":-100,"discharge_wh":"x","ev_wh":100000001}}') ->> 'ok',
                'true'::text);
reset role;
select t.gleich('unsinnige Momentwerte: alle null, geschätzt nur bei true',
                (select live from public.anlagen where id = :'d_id'),
                '{"pv_w": null, "load_w": null, "grid_w": null, "battery_w": null, "soc": null, "soc_geschaetzt": false, "verbraucher": null}'::jsonb);
select t.gleich('unsinnige Tageswerte: null (negative Ladeenergie, über 100 MWh)',
                (select heute - 'day' from public.anlagen where id = :'d_id'),
                '{"pv_wh": null, "load_wh": null, "import_wh": null, "export_wh": null, "charge_wh": null, "discharge_wh": null, "ev_wh": null}'::jsonb);
select t.gleich('unsinnige Tageswerte: Zeile mit 0 bzw. null',
                (select jsonb_build_array(pv_wh, load_wh, import_wh, ev_wh, charge_wh, discharge_wh) from public.tageswerte where anlage_id = :'d_id' and tag = '2026-12-08'),
                '[0, 0, 0, 0, null, null]'::jsonb);
select t.gleich('Störung, Fernwartung nur bei true; Abregelung nur als Objekt, Alarme nur als Liste',
                (select jsonb_build_array(stoerung, fernwartung, abregelung, alarme) from public.anlagen where id = :'d_id'),
                '[false, false, null, []]'::jsonb);

-- 500 Verbraucher, Namen mit HTML, Steuer- und Richtungszeichen, unbekannte Art, Einträge ohne Objekt
select t.als('');
select t.gleich('500 Verbraucher mit HTML und Steuerzeichen im Namen: Meldung gelingt',
                public.pi_melden(:'d_tok', jsonb_build_object('status', 'ok', 'live', jsonb_build_object('pv_w', 1000, 'verbraucher',
                  jsonb_build_array(1, 'x', null) || (select jsonb_agg(case when i > 20 then jsonb_build_object('w', i) else jsonb_build_object(
                    'name', '<script>alert(1)</script> ' || chr(7) || chr(8238) || 'Nr ' || i || repeat('y', 80),
                    'art', case when i = 1 then 'wallbox' else 'waermepumpe' end,
                    'w', case when i = 1 then to_jsonb('12'::text) else to_jsonb(i) end,
                    'status', repeat('s', 100) || chr(10), 'laedt', 'true', 'geheim', 'nicht speichern') end) from generate_series(1, 500) i)))) ->> 'ok',
                'true'::text);
reset role;
select t.gleich('höchstens 20 Verbraucher (Einträge ohne Objekt zählen mit, werden verworfen)',
                (select jsonb_array_length(live -> 'verbraucher') from public.anlagen where id = :'d_id'), 17);
select t.gleich('Name ohne Steuerzeichen, auf 60 Zeichen gekürzt; HTML bleibt Text',
                (select live -> 'verbraucher' -> 0 ->> 'name' from public.anlagen where id = :'d_id'),
                left('<script>alert(1)</script> Nr 1' || repeat('y', 80), 60));
select t.gleich('Status auf 40 Zeichen, laedt nur als Wahrheitswert, Zahl als Text gilt nicht',
                (select (live -> 'verbraucher' -> 0) - 'name' from public.anlagen where id = :'d_id'),
                jsonb_build_object('art', 'wallbox', 'w', null, 'status', repeat('s', 40), 'laedt', null));
select t.gleich('unbekannte Art wird «geraet», fremde Felder fallen weg',
                (select (live -> 'verbraucher' -> 1) - 'name' from public.anlagen where id = :'d_id'),
                jsonb_build_object('art', 'geraet', 'w', 2, 'status', repeat('s', 40), 'laedt', null));
select t.gleich('kein Name mit Steuer- oder Richtungszeichen gespeichert',
                (select count(*) from public.anlagen a, jsonb_array_elements(a.live -> 'verbraucher') e
                  where a.id = :'d_id' and (e ->> 'name' ~ '[\x01-\x1f‮]' or char_length(e ->> 'name') > 60)), 0::bigint);

-- Was gar kein Objekt ist
select t.als('');
select t.gleich('Momentwert und Tagessummen keine Objekte: Meldung gelingt',
                public.pi_melden(:'d_tok', '{"live":5,"heute":"gestern"}') ->> 'ok', 'true'::text);
select t.gleich('Meldung als Liste: gelingt', public.pi_melden(:'d_tok', '[1, 2]') ->> 'ok', 'true'::text);
select t.gleich('ungültiges Datum (Monat 13): Meldung gelingt',
                public.pi_melden(:'d_tok', '{"heute":{"day":"2026-13-45","pv_wh":1}}') ->> 'ok', 'true'::text);
reset role;
select t.gleich('ungültiges Datum: kein Tageswert, Tag null',
                (select jsonb_build_array(heute -> 'day', (select count(*) from public.tageswerte w where w.anlage_id = :'d_id' and w.pv_wh = 1))
                   from public.anlagen where id = :'d_id'), '[null, 0]'::jsonb);
select t.scheitert('zu grosse Meldung wird weiterhin abgelehnt',
                   format($$select public.pi_melden(%L, jsonb_build_object('x', (select jsonb_agg(md5(i::text)) from generate_series(1, 5000) i)))$$, :'d_tok'), '22023');

-- Hilfsfunktionen direkt (als Eigentümer)
select t.gleich('zahl: Grenzen eingeschlossen', jsonb_build_array(public.zahl('{"a":0}', 'a', 0, 100), public.zahl('{"a":100}', 'a', 0, 100),
                public.zahl('{"a":100.01}', 'a', 0, 100), public.zahl('{"a":-0.01}', 'a', 0, 100)), '[0, 100, null, null]'::jsonb);
select t.gleich('zahl: Text, Liste, null, fehlender Schlüssel', jsonb_build_array(public.zahl('{"a":"5"}', 'a', 0, 10), public.zahl('[5]', 'a', 0, 10),
                public.zahl(null, 'a', 0, 10), public.zahl('{"b":5}', 'a', 0, 10), public.zahl('{"a":5}', null, 0, 10)), '[null, null, null, null, null]'::jsonb);

-- ---------------------------------------------------------------- Wer sieht die neuen Spalten?
select t.als(:'kunde');
select t.gleich('Kunde sieht Auto und Batterie seiner Anlage',
                (select count(*) from public.messwerte where ev_w is not null) || '/' || (select count(*) from public.tageswerte where charge_wh is not null),
                '1/1'::text);
select t.gleich('Kunde sieht keine fremden Messwerte', (select count(*) from public.messwerte where anlage_id in (:'b_id', :'c_id', :'d_id')), 0::bigint);
select t.scheitert('Kunde kann Tageswerte nicht ändern', 'update public.tageswerte set charge_wh = 1', '42501');
select t.scheitert('Kunde kann zahl() nicht aufrufen', $$select public.zahl('{"a":1}', 'a', 0, 1)$$, '42501');
select t.scheitert('Kunde kann live_bereinigen() nicht aufrufen', $$select public.live_bereinigen('{}')$$, '42501');
select t.als(:'fremd');
select t.gleich('Fremder sieht keine Messwerte und Tageswerte',
                (select count(*) from public.messwerte where anlage_id in (:'a_id', :'b_id', :'c_id', :'d_id'))
                + (select count(*) from public.tageswerte where anlage_id in (:'a_id', :'b_id', :'c_id', :'d_id')), 0::bigint);
select t.als('');
select t.scheitert('nicht angemeldet: Messwerte mit ev_w nicht lesbar', 'select ev_w from public.messwerte', '42501');
select t.scheitert('nicht angemeldet: Tageswerte mit charge_wh nicht lesbar', 'select charge_wh from public.tageswerte', '42501');
select t.scheitert('nicht angemeldet: heute_bereinigen() nicht aufrufbar', $$select public.heute_bereinigen('{}')$$, '42501');
reset role;

-- Aufräumen (Anlagen samt Messwerten, Tageswerten und Mitgliedern)
delete from public.anlagen where id in (:'a_id', :'b_id', :'c_id', :'d_id');
