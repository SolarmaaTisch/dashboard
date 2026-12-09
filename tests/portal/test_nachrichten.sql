-- Stufe 4, Teil 4: Nachrichten. Rechte auf Tabelle und Funktionen, wer liest und schreibt (Kunde ohne, Solarmaa nur
-- mit Zwei-Faktor), Prüfung und Bereinigung des Texts, Grenze pro Stunde und pro Tag, gelesen/ungelesen pro Seite,
-- Absender (E-Mail von Solarmaa nie für Kunden), mehrere Kundenkonten, entferntes Mitglied, Anlage löschen.
-- Läuft auf neuen und hochgezogenen Datenbanken, auch mehrmals (räumt am Ende auf).
\set chef  '00000000-0000-0000-0000-000000000001'
\set kunde '00000000-0000-0000-0000-000000000002'
\set fremd '00000000-0000-0000-0000-000000000003'
\set zweit '00000000-0000-0000-0000-000000000004'
insert into public.admins (user_id) values (:'chef') on conflict do nothing;
insert into auth.users (id, email) values (:'zweit', 'zweit@example.ch') on conflict do nothing;

select t.gleich('nachrichten hat RLS', (select relrowsecurity from pg_class where oid = 'public.nachrichten'::regclass), true);
select t.gleich('keine Regel auf nachrichten (nur Funktionen)', (select count(*) from pg_policies where tablename = 'nachrichten'), 0::bigint);
select t.gleich('kein Tabellenrecht für anon und authenticated',
                (select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a
                  where has_table_privilege(r, 'public.nachrichten', a)), 0::bigint);
select t.gleich('Funktionen setzen search_path (security definer)',
                (select count(*) from pg_proc where (proname like 'nachricht\_%' or proname like 'nachrichten\_%') and prosecdef and proconfig is null), 0::bigint);
select t.gleich('Hilfsfunktionen für niemanden freigegeben',
                (select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['public.nachricht_text(text)', 'public.nachricht_rolle(uuid)']) f
                  where has_function_privilege(r, f, 'execute')), 0::bigint);
select t.gleich('anon darf keine Nachrichtenfunktion ausführen',
                (select count(*) from unnest(array['public.nachricht_senden(uuid, text)', 'public.nachrichten_liste(uuid, timestamptz, int, uuid)',
                                                   'public.nachrichten_gelesen(uuid, timestamptz)', 'public.nachrichten_ungelesen()']) f
                  where has_function_privilege('anon', f, 'execute')), 0::bigint);

select t.gleich('nachrichten_liste: genau eine Funktion (keine Überladung für PostgREST)',
                (select count(*) from pg_proc where proname = 'nachrichten_liste' and pronamespace = 'public'::regnamespace), 1::bigint);
select t.gleich('authenticated darf nachrichten_liste mit p_vor_id ausführen',
                has_function_privilege('authenticated', 'public.nachrichten_liste(uuid, timestamptz, int, uuid)', 'execute'), true);

select t.als(:'chef', 'aal2');
select (public.anlage_anlegen('Nachrichten Kunde') ->> 'id') as n_id \gset
select (public.anlage_anlegen('Nachrichten zweite') ->> 'id') as z_id \gset
select (public.anlage_anlegen('Nachrichten fremd') ->> 'id') as f_id \gset
select public.mitglied_setzen(:'n_id'::uuid, 'kunde@example.ch');
select public.mitglied_setzen(:'n_id'::uuid, 'zweit@example.ch');
select public.mitglied_setzen(:'z_id'::uuid, 'kunde@example.ch');
select public.mitglied_setzen(:'f_id'::uuid, 'fremd@example.ch');
reset role;

-- ---------------------------------------------------------------- Bereinigen des Texts (Hilfsfunktion, als Eigentümer)
select t.gleich('Text: Zeilenumbrüche bleiben, \r\n und \r werden \n', public.nachricht_text(E'a\r\nb\rc\nd'), E'a\nb\nc\nd');
select t.gleich('Text: Tabulator wird Leerzeichen', public.nachricht_text(E'a\tb'), 'a b');
select t.gleich('Text: Steuerzeichen (Glocke, Escape, C1) entfernt', public.nachricht_text(E'a\u0007b\u001bc\u0085d\u007fe'), 'abcde');
select t.gleich('Text: Richtungszeichen entfernt', public.nachricht_text(E'Rech‮nung⁦x⁩‎'), 'Rechnungx');
select t.gleich('Text: Leerzeichen und Zeilenumbrüche am Rand weg', public.nachricht_text(E'\n  Hallo\n  Welt  \n\n'), E'Hallo\n  Welt');
select t.gleich('Text: null wird leer', public.nachricht_text(null), '');

-- ---------------------------------------------------------------- Rechte: wer schreibt und liest
select t.als('');
select t.scheitert('nicht angemeldet: kein Senden', format($$select public.nachricht_senden(%L, 'Hallo')$$, :'n_id'), '42501');
select t.scheitert('nicht angemeldet: keine Liste', format($$select public.nachrichten_liste(%L)$$, :'n_id'), '42501');
select t.scheitert('nicht angemeldet: kein Gelesen', format($$select public.nachrichten_gelesen(%L)$$, :'n_id'), '42501');
select t.scheitert('nicht angemeldet: keine Ungelesenen', 'select public.nachrichten_ungelesen()', '42501');
select t.scheitert('nicht angemeldet: Tabelle gesperrt', 'select text from public.nachrichten', '42501');
select t.als(:'kunde');
select t.scheitert('Kunde kann die Tabelle nicht lesen', 'select text from public.nachrichten', '42501');
select t.scheitert('Kunde kann nicht direkt einfügen', format($$insert into public.nachrichten (anlage_id, von_solarmaa, text) values (%L, true, 'x')$$, :'n_id'), '42501');
select t.scheitert('Kunde: nicht in eine fremde Anlage schreiben', format($$select public.nachricht_senden(%L, 'Hallo')$$, :'f_id'), '42501');
select t.scheitert('Kunde: Liste einer fremden Anlage', format($$select public.nachrichten_liste(%L)$$, :'f_id'), '42501');
select t.scheitert('Kunde: fremde Anlage nicht als gelesen markieren', format($$select public.nachrichten_gelesen(%L)$$, :'f_id'), '42501');
select t.scheitert('Kunde: unbekannte Anlage', $$select public.nachricht_senden('00000000-0000-0000-0000-00000000abcd', 'Hallo')$$, '42501');
select t.scheitert('Kunde: Anlage null', $$select public.nachricht_senden(null, 'Hallo')$$, '42501');
select t.als(:'chef', 'aal1');
select t.scheitert('Solarmaa ohne Zwei-Faktor: kein Senden', format($$select public.nachricht_senden(%L, 'Hallo')$$, :'n_id'), '42501');
select t.scheitert('Solarmaa ohne Zwei-Faktor: keine Liste', format($$select public.nachrichten_liste(%L)$$, :'n_id'), '42501');
select t.scheitert('Solarmaa ohne Zwei-Faktor: kein Gelesen', format($$select public.nachrichten_gelesen(%L)$$, :'n_id'), '42501');
select t.scheitert('Solarmaa: Tabelle nicht direkt lesbar', 'select text from public.nachrichten', '42501');
select t.als(:'chef', 'aal2');
select t.scheitert('Solarmaa: unbekannte Anlage', $$select public.nachricht_senden('00000000-0000-0000-0000-00000000abcd', 'Hallo')$$, '02000');

-- ---------------------------------------------------------------- Prüfung des Texts beim Senden
select t.als(:'kunde');
select t.scheitert('leerer Text abgelehnt', format($$select public.nachricht_senden(%L, '')$$, :'n_id'), '22023');
select t.scheitert('null abgelehnt', format($$select public.nachricht_senden(%L, null)$$, :'n_id'), '22023');
select t.scheitert('nur Leerzeichen und Zeilenumbrüche abgelehnt', format($$select public.nachricht_senden(%L, E'   \n \t \r\n ')$$, :'n_id'), '22023');
select t.scheitert('nur Steuerzeichen abgelehnt', format($$select public.nachricht_senden(%L, E'\u0007‮')$$, :'n_id'), '22023');
select t.scheitert('4001 Zeichen abgelehnt', format($$select public.nachricht_senden(%L, repeat('x', 4001))$$, :'n_id'), '22023');
-- frühe Grenze vor dem Bereinigen: über 20000 Zeichen abgelehnt, auch wenn nach dem Bereinigen wenig übrig bliebe
select t.scheitert('über 20000 Zeichen vor dem Bereinigen abgelehnt', format($$select public.nachricht_senden(%L, repeat(' ', 20000) || 'x')$$, :'n_id'), '22023');
select set_config('t.anlage', :'n_id', false);
do $$
begin
  perform public.nachricht_senden(current_setting('t.anlage')::uuid, repeat(E'\u0007', 20001));
  raise exception 'FEHLGESCHLAGEN: 20001 Steuerzeichen angenommen';
exception when sqlstate '22023' then
  perform t.gleich('… mit derselben Meldung «zu lang» (nicht «leer»)', sqlerrm, 'Die Nachricht ist zu lang (höchstens 4000 Zeichen).'::text);
end;
$$;
reset role;
select t.gleich('nach allen Ablehnungen: nichts gespeichert', (select count(*) from public.nachrichten where anlage_id in (:'n_id', :'z_id', :'f_id')), 0::bigint);
select t.als(:'kunde');
select t.gleich('genau 20000 Zeichen vor dem Bereinigen: angenommen (bereinigt «x»)',
                (public.nachricht_senden(:'n_id'::uuid, repeat(' ', 19999) || 'x') ? 'id'), true);
reset role;
delete from public.nachrichten where anlage_id = :'n_id';
select t.scheitert('Prüfung in der Tabelle: 4001 Zeichen', format($$insert into public.nachrichten (anlage_id, von_solarmaa, text) values (%L, false, repeat('x', 4001))$$, :'n_id'), '23514');
select t.scheitert('Prüfung in der Tabelle: leer', format($$insert into public.nachrichten (anlage_id, von_solarmaa, text) values (%L, false, '')$$, :'n_id'), '23514');
select t.scheitert('Prüfung in der Tabelle: Steuerzeichen', format($$insert into public.nachrichten (anlage_id, von_solarmaa, text) values (%L, false, E'a\u0007b')$$, :'n_id'), '23514');
select t.scheitert('Prüfung in der Tabelle: Richtungszeichen', format($$insert into public.nachrichten (anlage_id, von_solarmaa, text) values (%L, false, E'a‮b')$$, :'n_id'), '23514');

-- ---------------------------------------------------------------- Senden und Lesen
select t.als(:'kunde');
select public.nachricht_senden(:'n_id'::uuid, repeat('y', 3991) || E'  \t\u0007  ende') ->> 'id' as m_lang \gset
select public.nachricht_senden(:'n_id'::uuid, E'  <img src=x onerror=alert(1)>\r\nZweite Zeile  ') ->> 'id' as m_k1 \gset
select t.als(:'zweit');
select public.nachricht_senden(:'n_id'::uuid, 'Vom zweiten Konto') ->> 'id' as m_k2 \gset
select t.als(:'chef', 'aal2');
select public.nachricht_senden(:'n_id'::uuid, 'Antwort von Solarmaa') ->> 'id' as m_s1 \gset
select t.als(:'kunde');
select public.nachricht_senden(:'z_id'::uuid, 'Zweite Anlage') ->> 'id' as m_z \gset
reset role;
select t.gleich('4000 Zeichen nach dem Bereinigen erlaubt (Steuerzeichen entfernt, Tabulator Leerzeichen)',
                (select char_length(text) || '/' || right(text, 10) from public.nachrichten where id = :'m_lang'), '4000/y     ende'::text);
select t.gleich('gespeichert: Text bereinigt, Absender, Seite',
                (select text || '|' || von_solarmaa || '|' || autor || '|' || autor_email from public.nachrichten where id = :'m_k1'),
                E'<img src=x onerror=alert(1)>\nZweite Zeile|false|' || :'kunde' || '|kunde@example.ch');
select t.gleich('Solarmaa-Nachricht: von_solarmaa, E-Mail gespeichert',
                (select von_solarmaa || '|' || autor_email from public.nachrichten where id = :'m_s1'), 'true|chef@solarmaa.ch'::text);

-- Liste für den Kunden: neueste zuerst; Solarmaa nur als «Solarmaa», eigene als «Sie», anderes Kundenkonto mit E-Mail
select t.als(:'kunde');
create temp table l as select public.nachrichten_liste(:'n_id'::uuid) as j;
select t.gleich('Kunde: 4 Nachrichten, neueste zuerst, Absender',
                (select string_agg((e ->> 'absender') || ':' || (e ->> 'eigene') || ':' || (e ->> 'neu'), ',' order by i)
                   from l, jsonb_array_elements(j -> 'nachrichten') with ordinality x(e, i)),
                'Solarmaa:false:true,zweit@example.ch:false:false,Sie:true:false,Sie:true:false'::text);
select t.gleich('Kunde: keine E-Mail von Solarmaa in der Antwort, kein Feld autor_email',
                (select (j::text like '%chef@solarmaa.ch%') || '/' || (select count(*) from jsonb_array_elements(j -> 'nachrichten') e where e ? 'autor_email' or e ? 'autor')
                   from l), 'false/0'::text);
select t.gleich('Kunde: Text unverändert als Text, mehr = false',
                (select (j -> 'nachrichten' -> 2 ->> 'text') || '|' || (j ->> 'mehr') from l), E'<img src=x onerror=alert(1)>\nZweite Zeile|false');
drop table l;
select t.gleich('Kunde, zweite Anlage: nur deren Nachricht',
                (select string_agg(e ->> 'text', ',') from jsonb_array_elements(public.nachrichten_liste(:'z_id'::uuid) -> 'nachrichten') e), 'Zweite Anlage'::text);
select t.als(:'zweit');
select t.gleich('zweites Kundenkonto sieht alle Nachrichten der Anlage, eigene als «Sie», die anderen mit E-Mail',
                (select string_agg(e ->> 'absender', ',' order by i) from jsonb_array_elements(public.nachrichten_liste(:'n_id'::uuid) -> 'nachrichten') with ordinality x(e, i)),
                'Solarmaa,Sie,kunde@example.ch,kunde@example.ch'::text);
select t.scheitert('zweites Kundenkonto: nicht in die zweite Anlage (kein Mitglied)', format($$select public.nachricht_senden(%L, 'x')$$, :'z_id'), '42501');
-- Liste für Solarmaa: E-Mails sichtbar
select t.als(:'chef', 'aal2');
select t.gleich('Solarmaa sieht E-Mails, eigene als «Sie», neu = Nachrichten der Kunden',
                (select string_agg((e ->> 'absender') || ':' || (e ->> 'neu'), ',' order by i) from jsonb_array_elements(public.nachrichten_liste(:'n_id'::uuid) -> 'nachrichten') with ordinality x(e, i)),
                'Sie:false,zweit@example.ch:true,kunde@example.ch:true,kunde@example.ch:true'::text);
select t.scheitert('Anzahl 0 abgelehnt', format($$select public.nachrichten_liste(%L, null, 0)$$, :'n_id'), '22023');
select t.scheitert('Anzahl 51 abgelehnt', format($$select public.nachrichten_liste(%L, null, 51)$$, :'n_id'), '22023');
-- Blättern: 2 neueste, dann ältere vor der ältesten gezeigten
select t.gleich('Blättern: 2 Nachrichten, mehr = true',
                (select jsonb_array_length(j -> 'nachrichten') || '/' || (j ->> 'mehr') from (select public.nachrichten_liste(:'n_id'::uuid, null, 2) j) x), '2/true'::text);
select (public.nachrichten_liste(:'n_id'::uuid, null, 2) -> 'nachrichten' -> 1 ->> 'erstellt') as vor \gset
select t.gleich('Blättern: ältere vor der zweiten, mehr = false',
                (select string_agg(e ->> 'id', ',' order by i) || '/' || (j ->> 'mehr')
                   from (select public.nachrichten_liste(:'n_id'::uuid, :'vor'::timestamptz, 2) j) x, jsonb_array_elements(j -> 'nachrichten') with ordinality y(e, i) group by j),
                :'m_k1' || ',' || :'m_lang' || '/false');
-- Blättern bei gleichem Zeitpunkt an der Seitengrenze: geschnitten wird nach dem Paar (erstellt, id)
reset role;
select (public.anlage_anlegen('Nachrichten gleiche Zeit') ->> 'id') as g_id \gset
insert into public.nachrichten (id, anlage_id, von_solarmaa, autor_email, text, erstellt)
select ('00000000-0000-0000-0000-0000000000a' || i)::uuid, :'g_id', false, 'kunde@example.ch', 'gleich ' || i, '2026-12-01 10:00:00.123456+00'
  from generate_series(1, 3) i;
select t.als(:'chef', 'aal2');
select (public.nachrichten_liste(:'g_id'::uuid, null, 2) -> 'nachrichten' -> 1) as g_letzte \gset
select t.gleich('gleiche Zeit: erste Seite die zwei mit grösserer id, mehr = true',
                (select string_agg(e ->> 'text', ',' order by i) || '/' || (j ->> 'mehr')
                   from (select public.nachrichten_liste(:'g_id'::uuid, null, 2) j) x, jsonb_array_elements(j -> 'nachrichten') with ordinality y(e, i) group by j),
                'gleich 3,gleich 2/true'::text);
select t.gleich('gleiche Zeit an der Seitengrenze: zweite Seite mit vor und vor_id bringt die dritte, mehr = false',
                (select string_agg(e ->> 'text', ',' order by i) || '/' || (j ->> 'mehr')
                   from (select public.nachrichten_liste(:'g_id'::uuid, (:'g_letzte'::jsonb ->> 'erstellt')::timestamptz, 2, (:'g_letzte'::jsonb ->> 'id')::uuid) j) x,
                        jsonb_array_elements(j -> 'nachrichten') with ordinality y(e, i) group by j),
                'gleich 1/false'::text);
select t.gleich('ohne vor_id (alte Seite): weiterhin nur nach Zeit geschnitten',
                jsonb_array_length(public.nachrichten_liste(:'g_id'::uuid, (:'g_letzte'::jsonb ->> 'erstellt')::timestamptz, 2) -> 'nachrichten'), 0);
select t.gleich('vor_id ohne vor: wird nicht beachtet (die neuesten)',
                jsonb_array_length(public.nachrichten_liste(:'g_id'::uuid, null, 50, '00000000-0000-0000-0000-0000000000a1') -> 'nachrichten'), 3);
select t.gleich('benannte Parameter wie von PostgREST (p_vor_id)',
                (select string_agg(e ->> 'text', ',') from jsonb_array_elements(public.nachrichten_liste(p_anlage => :'g_id'::uuid, p_vor => '2026-12-01 10:00:00.123456+00', p_vor_id => '00000000-0000-0000-0000-0000000000a3', p_anzahl => 50) -> 'nachrichten') e),
                'gleich 2,gleich 1'::text);
reset role;
delete from public.anlagen where id = :'g_id';
-- Solarmaa als Absender bei einem Kunden: auch ein zweites Solarmaa-Konto sieht für den Kunden nur «Solarmaa»
select t.als(:'kunde');
select t.gleich('Kunde: neu von Solarmaa ungelesen (Liste der Anlagen)',
                (select string_agg((e ->> 'anlage_id') || '=' || (e ->> 'anzahl'), ',') from jsonb_array_elements(public.nachrichten_ungelesen()) e), :'n_id' || '=1');

-- ---------------------------------------------------------------- Gelesen und ungelesen pro Seite
select t.als(:'chef', 'aal1');
select t.gleich('Solarmaa ohne Zwei-Faktor: Ungelesene leer', public.nachrichten_ungelesen(), '[]'::jsonb);
select t.als(:'chef', 'aal2');
select t.gleich('Solarmaa: 3 ungelesene Kundennachrichten in der ersten, 1 in der zweiten Anlage',
                (select count(*) || '/' || sum((e ->> 'anzahl')::int) filter (where e ->> 'anlage_id' = :'n_id') || '/' || sum((e ->> 'anzahl')::int) filter (where e ->> 'anlage_id' = :'z_id')
                   from jsonb_array_elements(public.nachrichten_ungelesen()) e where e ->> 'anlage_id' in (:'n_id', :'z_id', :'f_id')), '2/3/1'::text);
-- bis zur zweitneuesten Kundennachricht gelesen (p_bis): die neueste bleibt neu
reset role;
select (select erstellt from public.nachrichten where id = :'m_k1') as bis_k1 \gset
select t.als(:'chef', 'aal2');
select t.gleich('Solarmaa: gelesen bis p_bis markiert nur ältere (2)', public.nachrichten_gelesen(:'n_id'::uuid, :'bis_k1'::timestamptz), 2);
select t.gleich('… die neueste Kundennachricht bleibt neu',
                (select string_agg(e ->> 'neu', ',' order by i) from jsonb_array_elements(public.nachrichten_liste(:'n_id'::uuid) -> 'nachrichten') with ordinality x(e, i)), 'false,true,false,false'::text);
select t.gleich('Solarmaa: alles gelesen (1 weitere)', public.nachrichten_gelesen(:'n_id'::uuid), 1);
select t.gleich('Solarmaa: zweites Mal nichts mehr', public.nachrichten_gelesen(:'n_id'::uuid), 0);
select t.gleich('Solarmaa: Ungelesene nur noch zweite Anlage',
                (select string_agg((e ->> 'anlage_id') || '=' || (e ->> 'anzahl'), ',') from jsonb_array_elements(public.nachrichten_ungelesen()) e where e ->> 'anlage_id' in (:'n_id', :'z_id', :'f_id')), :'z_id' || '=1');
reset role;
select t.gleich('Solarmaa-Gelesen ändert die Kundenseite nicht',
                (select (gelesen_kunde_am is null) || '/' || (gelesen_solarmaa_am is null) from public.nachrichten where id = :'m_s1'), 'true/true'::text);
select t.als(:'kunde');
select t.gleich('Kunde: weiterhin 1 neu von Solarmaa', (select (e ->> 'anzahl') from jsonb_array_elements(public.nachrichten_ungelesen()) e where e ->> 'anlage_id' = :'n_id'), '1'::text);
select t.gleich('Kunde markiert gelesen: 1', public.nachrichten_gelesen(:'n_id'::uuid), 1);
select t.gleich('Kunde: keine Ungelesenen mehr', public.nachrichten_ungelesen(), '[]'::jsonb);
select t.als(:'zweit');
select t.gleich('gelesen gilt für die ganze Kundenseite: zweites Konto hat auch nichts Neues', public.nachrichten_ungelesen(), '[]'::jsonb);
reset role;
select t.gleich('Kunden-Gelesen setzt nur gelesen_kunde_am, eigene Nachrichten unberührt',
                (select string_agg((gelesen_kunde_am is not null) || ':' || (gelesen_solarmaa_am is not null), ',' order by erstellt) from public.nachrichten where anlage_id = :'n_id'),
                'false:true,false:true,false:true,true:false'::text);
select t.als(:'fremd');
select t.gleich('Konto mit anderer Anlage: keine Ungelesenen fremder Anlagen', public.nachrichten_ungelesen(), '[]'::jsonb);

-- ---------------------------------------------------------------- Grenzen pro Stunde und pro Tag
-- 8 weitere Nachrichten (mit den 2 von oben 10 in der letzten Stunde), dann ist Schluss
select t.als(:'kunde');
select public.nachricht_senden(:'n_id'::uuid, 'Nachricht ' || i) from generate_series(1, 8) i;
select t.scheitert('11. Nachricht in einer Stunde abgelehnt', format($$select public.nachricht_senden(%L, 'eine zu viel')$$, :'n_id'), 'P0001');
select set_config('t.anlage', :'n_id', false);
do $$
begin
  perform public.nachricht_senden(current_setting('t.anlage')::uuid, 'eine zu viel');
  raise exception 'FEHLGESCHLAGEN: 11. Nachricht angenommen';
exception when sqlstate 'P0001' then
  perform t.gleich('… mit verständlicher Meldung', sqlerrm, 'Sie haben in der letzten Stunde schon 10 Nachrichten gesendet. Bitte später erneut senden; Ihr Text bleibt stehen.'::text);
end;
$$;
select t.gleich('Grenze gilt pro Anlage: in der zweiten Anlage geht es', (public.nachricht_senden(:'z_id'::uuid, 'andere Anlage') ? 'id'), true);
select t.als(:'zweit');
select t.gleich('Grenze gilt pro Konto: zweites Konto darf in derselben Anlage', (public.nachricht_senden(:'n_id'::uuid, 'zweites Konto') ? 'id'), true);
-- Nachrichten über eine Stunde alt: zählen für die Stunde nicht mehr, aber für 24 Stunden
reset role;
update public.nachrichten set erstellt = erstellt - interval '2 hours' where autor = :'kunde' and anlage_id = :'n_id';
select t.als(:'kunde');
select t.gleich('nach einer Stunde: wieder erlaubt', (public.nachricht_senden(:'n_id'::uuid, 'wieder da') ? 'id'), true);
reset role;
-- auf 30 in 24 Stunden auffüllen (älter als eine Stunde)
insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text, erstellt)
select :'n_id', false, :'kunde', 'kunde@example.ch', 'aufgefüllt', now() - interval '3 hours'
  from generate_series(1, 30 - (select count(*) from public.nachrichten where autor = :'kunde' and anlage_id = :'n_id' and erstellt > now() - interval '24 hours'));
select t.als(:'kunde');
select t.scheitert('31. Nachricht in 24 Stunden abgelehnt', format($$select public.nachricht_senden(%L, 'Tag voll')$$, :'n_id'), 'P0001');
do $$
begin
  perform public.nachricht_senden(current_setting('t.anlage')::uuid, 'Tag voll');
  raise exception 'FEHLGESCHLAGEN: 31. Nachricht angenommen';
exception when sqlstate 'P0001' then
  perform t.gleich('… mit verständlicher Meldung', sqlerrm, 'Sie haben in den letzten 24 Stunden schon 30 Nachrichten gesendet. Bitte später erneut senden; Ihr Text bleibt stehen.'::text);
end;
$$;
reset role;
select t.gleich('… und nicht gespeichert', (select count(*) from public.nachrichten where text in ('eine zu viel', 'Tag voll')), 0::bigint);
update public.nachrichten set erstellt = now() - interval '25 hours' where autor = :'kunde' and anlage_id = :'n_id';
select t.als(:'kunde');
select t.gleich('nach 24 Stunden: wieder erlaubt', (public.nachricht_senden(:'n_id'::uuid, 'neuer Tag') ? 'id'), true);
-- Solarmaa hat dieselbe Grenze
select t.als(:'chef', 'aal2');
select public.nachricht_senden(:'z_id'::uuid, 'Solarmaa ' || i) from generate_series(1, 10) i;
select t.scheitert('Solarmaa: 11. Nachricht in einer Stunde abgelehnt', format($$select public.nachricht_senden(%L, 'zu viel')$$, :'z_id'), 'P0001');
reset role;

-- ---------------------------------------------------------------- Entferntes Mitglied, gelöschtes Konto, Anlage löschen
select t.als(:'chef', 'aal2');
select public.mitglied_setzen(:'n_id'::uuid, 'zweit@example.ch', true);
select t.als(:'zweit');
select t.scheitert('entferntes Mitglied: keine Liste mehr', format($$select public.nachrichten_liste(%L)$$, :'n_id'), '42501');
select t.scheitert('entferntes Mitglied: kein Senden mehr', format($$select public.nachricht_senden(%L, 'x')$$, :'n_id'), '42501');
select t.gleich('entferntes Mitglied: keine Ungelesenen', public.nachrichten_ungelesen(), '[]'::jsonb);
reset role;
delete from auth.users where id = :'zweit';
select t.gleich('gelöschtes Konto: Nachrichten bleiben, autor leer', (select count(*) from public.nachrichten where text in ('Vom zweiten Konto', 'zweites Konto') and autor is null), 2::bigint);
select t.als(:'kunde');
select t.gleich('Kunde sieht Nachricht des gelöschten Kontos mit der gespeicherten E-Mail',
                (select e ->> 'absender' from jsonb_array_elements(public.nachrichten_liste(:'n_id'::uuid, null, 50) -> 'nachrichten') e where e ->> 'text' = 'zweites Konto'), 'zweit@example.ch'::text);
-- Absender ohne gespeicherte E-Mail: «Kunde»
reset role;
insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text) values (:'z_id', false, null, '', 'ohne E-Mail');
select t.als(:'kunde');
select t.gleich('Kunde: Absender ohne E-Mail heisst «Kunde»',
                (select e ->> 'absender' from jsonb_array_elements(public.nachrichten_liste(:'z_id'::uuid) -> 'nachrichten') e where e ->> 'text' = 'ohne E-Mail'), 'Kunde'::text);
select t.als(:'chef', 'aal2');
select t.gleich('Solarmaa: Absender ohne E-Mail heisst «Kunde»',
                (select e ->> 'absender' from jsonb_array_elements(public.nachrichten_liste(:'z_id'::uuid) -> 'nachrichten') e where e ->> 'text' = 'ohne E-Mail'), 'Kunde'::text);
select public.anlage_loeschen(:'n_id'::uuid);
reset role;
select t.gleich('Anlage gelöscht: ihre Nachrichten mitgelöscht', (select count(*) from public.nachrichten where anlage_id = :'n_id'), 0::bigint);
select t.gleich('andere Anlagen behalten ihre Nachrichten', (select count(*) > 0 from public.nachrichten where anlage_id = :'z_id'), true);

-- Aufräumen
delete from public.anlagen where id in (:'n_id', :'z_id', :'f_id');
