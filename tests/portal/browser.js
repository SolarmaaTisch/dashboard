// Abläufe der Portal-Seite im Browser (Handy-Format) gegen die Attrappe. Gestartet von
// run.sh --browser:  node browser.js <url-der-attrappe> <repo>   (PGHOST/PGPORT/PGDATABASE gesetzt)
// Braucht Playwright (wird hier nicht installiert). Den Pi spielt pi_ablauf.py --runde.
"use strict";
const { chromium, devices } = require("playwright");
const { execFileSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const [URL_, REPO] = process.argv.slice(2);
const PW = "test-passwort-1";
const CHEF = "00000000-0000-0000-0000-000000000001";
const GEHEIM = ["ablauf-smartme-schluessel-1", "ablauf-easee-passwort-2"];
const piDir = fs.mkdtempSync(path.join(os.tmpdir(), "smpi-browser."));
let browser, seite, schritt = "Start";

function ok(was, bedingung, detail = "") {
  if (!bedingung) throw new Error(`${was} ${detail}`);
  console.log(`ok - ${was}`);
}
const sql = (stmt) => execFileSync("psql", ["-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-c", stmt], { encoding: "utf8" }).trim();
function piRunde(token, ordner = piDir) {
  const aus = execFileSync("python3", [path.join(REPO, "tests/portal/pi_ablauf.py"), URL_, "--runde", ordner, token], { encoding: "utf8" });
  return JSON.parse(aus.trim().split("\n").pop());
}

(async () => {
  sql(`insert into public.admins (user_id) values ('${CHEF}') on conflict do nothing`);
  browser = await chromium.launch();
  const ctx = await browser.newContext({ ...devices["iPhone 13"] });
  const p = await ctx.newPage();
  seite = p;
  const fehler = [], antworten = [];
  p.on("pageerror", (e) => fehler.push(`Seitenfehler: ${e.message}`));
  p.on("console", (m) => { if (m.type() === "error" && !/Failed to load resource/.test(m.text())) fehler.push(`Konsole: ${m.text()}`); });
  p.on("response", (r) => { if (r.status() >= 400) antworten.push(`${r.status()} ${r.request().method()} ${new URL(r.url()).pathname}`); });
  await p.addInitScript(() => document.addEventListener("securitypolicyviolation", (e) => { window.__csp = (window.__csp || []).concat(`${e.violatedDirective} ${e.blockedURI}`); }));
  // Erwartete Fehlantworten (z. B. absichtlich falscher Code) aus der Liste nehmen; alles andere ist ein Befund
  const erwartet = (muster, was) => {
    const i = antworten.findIndex((a) => muster.test(a));
    ok(was, i >= 0, `(keine Antwort passend zu ${muster}; gesehen: ${antworten.join(", ")})`);
    antworten.splice(i, 1);
  };
  const pruefen = async (wo) => {
    schritt = wo;
    const a = await p.evaluate(() => ({
      breit: document.documentElement.scrollWidth > document.documentElement.clientWidth + 1,
      klein: [...document.querySelectorAll("button, input, textarea, select, a")].filter((e) => { const r = e.getBoundingClientRect(); return r.width && !e.closest("[hidden]") && r.height < 44; }).map((e) => e.id || e.className),
      csp: window.__csp || [],
    }));
    ok(`${wo}: kein seitliches Überlaufen`, !a.breit);
    ok(`${wo}: Bedienelemente mindestens 44 px`, a.klein.length === 0, JSON.stringify(a.klein));
    ok(`${wo}: keine CSP-Verstösse, keine Skriptfehler, keine unerwarteten Fehlantworten`, a.csp.length + fehler.length + antworten.length === 0, JSON.stringify([a.csp, fehler, antworten]));
  };
  // Direkter Aufruf an der Seite vorbei, mit der Sitzung des angemeldeten Kontos
  const direkt = (pfad, body) => p.evaluate(async ([pfad_, body_]) => {
    const s = JSON.parse(localStorage.getItem("sm_portal"));
    const r = await fetch(window.PORTAL.url + pfad_, { method: body_ ? "POST" : "GET", body: body_ ? JSON.stringify(body_) : undefined, headers: { apikey: window.PORTAL.key, Authorization: `Bearer ${s.access}`, "Content-Type": "application/json" } });
    let d = null; try { d = await r.json(); } catch (e) { /* leer */ }
    return { status: r.status, d };
  }, [pfad, body]);
  const anmelden = async (mail) => {
    await p.waitForSelector("#vLogin:not([hidden])");
    await p.fill("#email", mail); await p.fill("#pw", PW); await p.tap("#loginBtn");
  };
  const abmelden = async () => { await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])"); };
  const zweimal = async (sel) => { await p.tap(sel); await p.tap(sel); };
  const befehl = (n = 1) => p.locator(`#fernBefehle li:nth-child(${n})`);
  const warteStand = (text) => p.waitForFunction((t) => (document.querySelector("#fernBefehle li")?.textContent || "").includes(t), text, { timeout: 20000 });

  // ---------------------------------------------------------------- Anmelden, Anlage anlegen
  schritt = "Anmeldung";
  await p.goto(URL_ + "/");
  await p.waitForSelector("#vLogin:not([hidden])");
  const zustandSeite = () => p.evaluate(() => [...document.querySelectorAll("[id]")].map((e) => `${e.id}:${e.hidden ? "h" : ""}${e.disabled ? "d" : ""}`));
  const frisch = await zustandSeite();
  const wieFrisch = async (wo) => {
    const jetzt = await zustandSeite(), abw = jetzt.filter((z, i) => z !== frisch[i]);
    ok(`${wo}: hidden/disabled aller Elemente wie auf der frisch geladenen Seite`, jetzt.length === frisch.length && abw.length === 0, JSON.stringify(abw));
  };
  ok("verstecktes Formular «Neue Anlage» ist unsichtbar", !(await p.isVisible("#fAdd")));
  await p.fill("#email", "chef@solarmaa.ch"); await p.fill("#pw", "falsch"); await p.tap("#loginBtn");
  await p.waitForSelector("#loginErr:not([hidden])");
  erwartet(/^400 POST \/auth\/v1\/token/, "falsches Passwort wird abgelehnt");
  await anmelden("chef@solarmaa.ch");
  await p.waitForSelector("#addOpen:not([hidden])");
  await p.tap("#addOpen"); await p.fill("#aName", "Browser-Anlage"); await p.fill("#aOrt", "Biel"); await p.fill("#aKwp", "240");
  await p.tap("#fAdd button[type=submit]");
  await p.waitForSelector("#tokenBox:not([hidden])");
  const block = await p.textContent("#tokenText");
  const token = block.match(/token = "([0-9a-f]+)"/)[1];
  ok("Block für den Pi enthält fernwartung = true mit Hinweis", /\n# Fernwartung durch Solarmaa \(auf false setzen, wenn nicht vereinbart\)\nfernwartung = true\n/.test(block));
  await pruefen("Liste mit Token");
  await p.tap("#tokenClose");
  ok("Pi meldet sich", piRunde(token).fehler === null);

  // ---------------------------------------------------------------- Ablauf 2: ohne Zwei-Faktor gesperrt
  await p.reload(); await p.waitForSelector(".plant");
  await p.tap(".plant"); await p.waitForSelector("#mfaNeu:not([hidden])");
  const anlage = await p.evaluate(() => JSON.parse(localStorage.getItem("sm_portal")) && document.querySelector("#pName").textContent);
  ok("Anlage geöffnet", anlage === "Browser-Anlage");
  const aId = sql("select id from public.anlagen where name = 'Browser-Anlage'");
  ok("ohne Zwei-Faktor: Knöpfe gesperrt", (await p.isDisabled("#fernUpdate")) && (await p.isDisabled("#fernKonfigLaden")));
  ok("ohne Zwei-Faktor: Hinweis", /Zwei-Faktor/.test(await p.textContent("#fernHinweis")));
  let r = await direkt("/rest/v1/rpc/befehl_anlegen", { p_anlage: aId, p_art: "update" });
  ok("ohne Zwei-Faktor: direkter Befehl 403", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/befehl_anlegen/, "… und als Fehlantwort gesehen");
  r = await direkt(`/rest/v1/anlagen_konfig?select=text,stand&anlage_id=eq.${aId}`);
  ok("ohne Zwei-Faktor: Konfiguration leer", r.status === 200 && Array.isArray(r.d) && r.d.length === 0, JSON.stringify(r));
  await zweimal("#tokenNew");
  await p.waitForSelector("#memErr:not([hidden])");
  ok("Neuer Pi-Token ohne Zwei-Faktor: verständliche Meldung", /Zwei-Faktor-Anmeldung nötig.*Fernwartung/.test(await p.textContent("#memErr")));
  erwartet(/^403 POST \/rest\/v1\/rpc\/anlage_token_neu/, "Neuer Pi-Token ohne Zwei-Faktor abgelehnt");
  await p.fill("#mEmail", "kunde@example.ch"); await p.tap("#fMember button"); await p.waitForSelector("#members button");
  await pruefen("Anlage ohne Zwei-Faktor");

  // ---------------------------------------------------------------- Ablauf 1: Zwei-Faktor einrichten
  await p.tap("#mfaSetup"); await p.waitForSelector("#mfaEnroll:not([hidden])");
  await p.waitForFunction(() => { const i = document.querySelector("#mfaQr"); return i.complete && i.naturalWidth > 0; });
  ok("QR-Code wird angezeigt (CSP erlaubt das Bild)", await p.isVisible("#mfaQr"));
  ok("Schlüssel wird angezeigt", (await p.textContent("#mfaSecret")).length > 10);
  await pruefen("Zwei-Faktor einrichten");
  await p.fill("#mfaEnrollCode", "111111"); await p.tap("#mfaEnroll button[type=submit]");
  await p.waitForSelector("#mfaErr:not([hidden])");
  ok("falscher Code: Meldung", /Code falsch/.test(await p.textContent("#mfaErr")));
  erwartet(/^422 POST \/auth\/v1\/factors\/.+\/verify/, "falscher Code wird abgelehnt");
  await p.fill("#mfaEnrollCode", "424242"); await p.tap("#mfaEnroll button[type=submit]");
  await p.waitForSelector("#mfaOk:not([hidden])");
  ok("nach dem Aktivieren: Schlüssel und QR-Code nicht mehr im Dokument",
    (await p.textContent("#mfaSecret")) === "" && (await p.getAttribute("#mfaQr", "src")) === null && !(await p.content()).includes("TESTSECRET"));
  ok("Schlüssel liegt nicht im Browser-Speicher", !(await p.evaluate(() => JSON.stringify(localStorage))).includes("TESTSECRET"));
  await p.waitForFunction(() => !document.querySelector("#fernUpdate").disabled);
  ok("mit Zwei-Faktor: Knöpfe aktiv, kein Hinweis", !(await p.isDisabled("#fernKonfigLaden")) && (await p.isHidden("#fernHinweis")));

  // ---------------------------------------------------------------- Ablauf 4: Konfiguration ändern
  await p.tap("#fernKonfigLaden"); await p.waitForSelector("#fernKonfig:not([hidden])");
  const konfig = await p.inputValue("#fernKonfig");
  ok("Konfiguration geladen, Geheimnisse verdeckt", konfig.includes("********") && !GEHEIM.some((g) => konfig.includes(g)) && !konfig.includes(token));
  await pruefen("Konfiguration geladen");
  await p.fill("#fernKonfig", konfig.replace("Ablauf Alt", "Vom Portal geändert"));
  await zweimal("#fernKonfigSenden");
  await warteStand("wartet auf den Pi");
  ok("nach dem Senden ist das Textfeld leer und versteckt", (await p.inputValue("#fernKonfig")) === "" && (await p.isHidden("#fernKonfig")));
  ok("Nutzlast ist nicht lesbar", (await direkt(`/rest/v1/befehle?select=nutzlast&anlage_id=eq.${aId}`)).status === 403);
  erwartet(/^403 GET \/rest\/v1\/befehle/, "… Abfrage der Nutzlast abgelehnt");
  ok("Pi holt den Befehl ab und startet neu", piRunde(token).neustart === true);
  await warteStand("abgeholt, läuft");
  const datei = () => fs.readFileSync(path.join(piDir, "config.toml"), "utf8");
  ok("Pi hat gespeichert, Geheimnisse erhalten", datei().includes('name = "Vom Portal geändert"') && GEHEIM.every((g) => datei().includes(g)));
  piRunde(token);                                    // neuer Prozess = Dienst neu gestartet
  await warteStand("erledigt");
  ok("Quittung wird angezeigt", /läuft mit neuer Konfiguration/.test(await befehl().textContent()));
  await pruefen("Befehl erledigt");

  // ---------------------------------------------------------------- Anlage erneut öffnen, Antworten verzögert
  await p.tap("#back"); await p.waitForSelector(".plant");
  await p.route("**/rest/v1/messwerte*", async (route) => { await new Promise((res) => setTimeout(res, 1500)); await route.continue(); });
  await p.tap(".plant"); await p.waitForSelector("#vPlant:not([hidden])");
  ok("während die Anlage lädt, sind die Knöpfe der Fernwartung gesperrt", (await p.isDisabled("#fernUpdate")) && (await p.isDisabled("#fernKonfigLaden")));
  await p.evaluate(() => { for (const id of ["fernKonfigLaden", "fernUpdate", "fernUpdate"]) { const b = document.getElementById(id); b.disabled = false; b.click(); b.disabled = true; } });
  await p.waitForFunction(() => !document.querySelector("#fernUpdate").disabled, null, { timeout: 15000 });
  await p.unroute("**/rest/v1/messwerte*");
  await warteStand("erledigt");
  ok("kein Befehl ohne Anlage gesendet", (await p.locator("#fernBefehle li").count()) === 1 && (await p.isHidden("#fernErr")));
  await pruefen("Anlage mit verzögerten Antworten");

  // ---------------------------------------------------------------- Ablauf 5: gesperrter Abschnitt
  await p.tap("#fernKonfigLaden"); await p.waitForFunction(() => document.querySelector("#fernKonfig").value.includes("Vom Portal geändert"));
  const konfig2 = await p.inputValue("#fernKonfig");
  await p.fill("#fernKonfig", konfig2.replace("fernwartung = true", "fernwartung = false"));
  await zweimal("#fernKonfigSenden"); await warteStand("wartet auf den Pi");
  const vorher = datei();
  piRunde(token);
  await warteStand("fehler");
  ok("Änderung in [portal]: verständlicher Fehler", /\[portal\] kann nur vor Ort geändert werden/.test(await befehl().textContent()));
  ok("Datei auf dem Pi unverändert", datei() === vorher);

  // ---------------------------------------------------------------- Ablauf 6: Update ohne Einrichtung
  await zweimal("#fernUpdate"); await warteStand("wartet auf den Pi");
  piRunde(token);
  await warteStand("fehler");
  ok("Update in der Demo: Fehler mit Text", /Web-Update ist auf diesem Gerät nicht eingerichtet/.test(await befehl().textContent()));

  // ---------------------------------------------------------------- Ablauf 11: Ergebnis ist nur Text
  sql(`update public.befehle set ergebnis = '<script>window.xss = 1</script><img src=x onerror="window.xss = 1"> ' || repeat('SehrLangesWortOhneLeerzeichen', 40) where id = (select id from public.befehle order by erstellt desc limit 1)`);
  await p.tap("#back"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForFunction(() => (document.querySelector("#fernBefehle li")?.textContent || "").includes("<script>"));
  await p.waitForTimeout(300);
  ok("HTML im Ergebnis wird als Text gezeigt, nichts ausgeführt", (await p.evaluate(() => window.xss)) === undefined && (await p.locator("#fernBefehle img, #fernBefehle script").count()) === 0);
  await pruefen("langes Ergebnis mit HTML");

  // ---------------------------------------------------------------- Update verschoben: kein roter Fehler
  sql(`update public.befehle set status = 'fehler', ergebnis = 'Verschoben: Anlage wird gerade abgeregelt. Später erneut starten (oder: sudo solarmaa-update --erzwingen).' where id = (select id from public.befehle order by erstellt desc limit 1)`);
  await p.tap("#back"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForFunction(() => (document.querySelector("#fernBefehle li")?.textContent || "").includes("Verschoben:"));
  const pille = p.locator("#fernBefehle li").first().locator(".pill");
  ok("verschobenes Update: neutral «verschoben», nicht «fehler»",
     (await pille.textContent()) === "verschoben" && !(await pille.getAttribute("class")).includes("bad"));

  // ---------------------------------------------------------------- Ablauf 9: Pi kommt nicht, Befehl verfällt
  await zweimal("#fernUpdate"); await warteStand("wartet auf den Pi");
  sql("update public.befehle set erstellt = now() - interval '2 hours' where status = 'offen'");
  await p.tap("#back"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForFunction(() => /Update\s*verfallen/.test(document.querySelector("#fernBefehle").textContent));      // steht wegen des Alters zuunterst
  ok("nicht abgeholter Befehl: verfallen", true);
  sql("update public.befehle set status = 'gesendet', gesendet_am = now() - interval '50 minutes' where status = 'offen'");
  await p.tap("#back"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForFunction(() => document.querySelector("#fernBefehle").textContent.includes("keine Quittung"));
  ok("abgeholt, nie quittiert: keine Quittung", true);

  // ---------------------------------------------------------------- Ablauf 10: Abmelden räumt auf
  await p.tap("#fernKonfigLaden"); await p.waitForSelector("#fernKonfig:not([hidden])");
  await p.fill("#mEmail", "rest@example.ch");
  await p.evaluate(() => { document.getElementById("email").value = "chef@solarmaa.ch"; });     // wie nach einer Anmeldung ohne Neuladen
  ok("vor dem Abmelden steht der Zustand der Anlage im Dokument", (await p.textContent("#pState")).length > 0);
  await abmelden();
  const rest = await p.evaluate(() => ({ text: document.querySelector("#fernKonfig").value, liste: document.querySelector("#fernBefehle").children.length,
    secret: document.querySelector("#mfaSecret").textContent, felder: ["email", "pw", "mEmail", "mfaCode", "mfaEnrollCode", "aName"].map((id) => document.getElementById(id).value).join(""), zustand: document.querySelector("#pState").textContent, qr: document.querySelector("#mfaQr").getAttribute("src"), html: document.documentElement.outerHTML, speicher: JSON.stringify(localStorage) }));
  ok("nach dem Abmelden: Textfeld, Befehlsliste, Schlüssel und QR-Code leer", rest.text === "" && rest.liste === 0 && rest.secret === "" && rest.qr === null);
  ok("nach dem Abmelden: nichts von der Anlage im Dokument oder Speicher", !/Vom Portal geändert|ablauf-|TESTSECRET|Browser-Anlage|chef@|api_key/.test(rest.html) && rest.speicher === "{}",
    `(gefunden: ${(rest.html.match(/.{30}(Vom Portal geändert|ablauf-|TESTSECRET|Browser-Anlage|chef@|api_key).{30}/s) || [""])[0]}; Speicher: ${rest.speicher})`);
  ok("Karte Fernwartung versteckt", await p.isHidden("#pFern"));
  await wieFrisch("nach dem Abmelden eines Solarmaa-Kontos mit Zwei-Faktor");
  ok("nach dem Abmelden: Eingabefelder (E-Mail, Kunde) und Zustand der Anlage leer", rest.felder === "" && rest.zustand === "", JSON.stringify([rest.felder, rest.zustand]));

  // ---------------------------------------------------------------- Zweite Anmeldung: Code statt Einrichtung
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForSelector("#fMfa:not([hidden])");
  ok("neue Anmeldung beginnt ohne Zwei-Faktor", (await p.isDisabled("#fernUpdate")) && (await p.isHidden("#mfaNeu")));
  await p.fill("#mfaCode", "12"); await p.tap("#fMfa button[type=submit]");
  await p.waitForSelector("#mfaErr:not([hidden])");
  ok("unvollständiger Code: Meldung ohne Anfrage", /6-stelligen Code/.test(await p.textContent("#mfaErr")));
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]");
  await p.waitForSelector("#mfaOk:not([hidden])");
  await pruefen("Zwei-Faktor bestätigt");

  // ---------------------------------------------------------------- Zwei Anlagen: verspätete Antworten, Rückfragen
  const A = "Browser-Anlage", B = "Zweite Anlage";
  const tokB = JSON.parse(sql(`select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false); select public.anlage_anlegen('${B}')`).split("\n").pop()).token;
  const piDirB = fs.mkdtempSync(path.join(os.tmpdir(), "smpi-browser-b."));
  ok("zweite Anlage meldet sich", piRunde(tokB, piDirB).fehler === null);
  const bId = sql(`select id from public.anlagen where name = '${B}'`);
  const oeffne = async (name) => { await p.tap(`.plant:has-text("${name}")`); await p.waitForFunction((n) => document.querySelector("#pName").textContent === n, name); };
  const zurListe = async () => { await p.tap("#back"); await p.waitForSelector("#vList:not([hidden]) .plant"); };
  const gesendet = [];
  const mitschnitt = (r) => { if (/befehl_anlegen|anlage_token_neu|anlagen_konfig|\/befehle\?/.test(r.url())) gesendet.push(`${r.url()} ${r.postData() || ""}`); };
  p.on("request", mitschnitt);
  await zurListe();
  // Antwort für Anlage A kommt erst, wenn längst Anlage B angezeigt wird
  const langsamA = new RegExp("/rest/v1/messwerte.*" + aId);
  await p.route(langsamA, async (route) => { await new Promise((res) => setTimeout(res, 3000)); await route.continue().catch(() => {}); });
  await oeffne(A); await zurListe(); await oeffne(B);
  gesendet.length = 0;
  await p.waitForTimeout(4000);                      // die verspätete Antwort von A ist jetzt da
  await p.waitForFunction(() => !document.querySelector("#fernUpdate").disabled);
  ok("verspätete Antwort von A ändert die angezeigte Anlage B nicht", (await p.textContent("#pName")) === B);
  await p.tap("#fernKonfigLaden"); await p.waitForSelector("#fernKonfig:not([hidden])");
  const konfigB = await p.inputValue("#fernKonfig");
  ok("unter Anlage B wird die Konfiguration von B geladen", konfigB.includes('name = "Ablauf Alt"') && !konfigB.includes("Vom Portal geändert"));
  await zweimal("#fernUpdate"); await warteStand("wartet auf den Pi");
  const befehle = gesendet.filter((g) => /befehl_anlegen/.test(g));
  ok("«Update auslösen» geht an die angezeigte Anlage B", befehle.length === 1 && befehle[0].includes(bId), JSON.stringify(befehle));
  ok("kein einziger Aufruf der Fernwartung mit der ID von A", !gesendet.some((g) => g.includes(aId)), JSON.stringify(gesendet.filter((g) => g.includes(aId))));
  ok("in der Datenbank: kein neuer Befehl für A", sql(`select count(*) from public.befehle where anlage_id = '${aId}' and status = 'offen'`) === "0");
  // Konfiguration von B geladen, dann zu A gewechselt: nichts davon bleibt, «senden» ist weg
  await zurListe(); await p.unroute(langsamA); await oeffne(A);
  await p.waitForFunction(() => !document.querySelector("#fernUpdate").disabled);
  ok("nach dem Wechsel zu A: geladene Konfiguration von B ist weg", (await p.inputValue("#fernKonfig")) === "" && (await p.isHidden("#fernKonfigSenden")));
  sql("update public.befehle set status = 'verfallen' where status = 'offen'");
  // Rückfrage «Wirklich?» gilt nur für die Anlage, bei der sie gestellt wurde
  const hashB = () => sql(`select token_hash from public.anlagen where id = '${bId}'`);
  const vorher2 = hashB();
  await p.tap("#tokenNew");
  ok("erster Klick fragt nach", /Wirklich/.test(await p.textContent("#tokenNew")));
  await p.tap("#fernUpdate");
  await zurListe(); await oeffne(B);
  await p.waitForFunction(() => !document.querySelector("#fernUpdate").disabled);
  ok("Rückfragen sind nach dem Anlagenwechsel zurückgesetzt", (await p.textContent("#tokenNew")) === "Neuen Pi-Token erzeugen" && (await p.textContent("#fernUpdate")) === "Update auslösen");
  gesendet.length = 0;
  await p.tap("#tokenNew"); await p.tap("#fernUpdate"); await p.waitForTimeout(700);
  ok("ein einzelner Klick bei B löst nichts aus", hashB() === vorher2 && !gesendet.some((g) => /anlage_token_neu|befehl_anlegen/.test(g)), JSON.stringify(gesendet));
  await p.waitForFunction(() => document.querySelector("#tokenNew").textContent === "Neuen Pi-Token erzeugen" && document.querySelector("#fernUpdate").textContent === "Update auslösen", null, { timeout: 15000 });
  ok("Rückfragen verfallen nach einigen Sekunden von selbst", true);
  await p.tap("#tokenNew"); await zurListe();
  ok("Rückfrage ist auch nach dem Wechsel zur Liste zurückgesetzt", (await p.evaluate(() => document.querySelector("#tokenNew").dataset.sure)) !== "1");
  p.off("request", mitschnitt);

  // Mitglieder: Während B lädt, zeigt die Ansicht nichts von A, und nichts geht an die falsche Anlage
  await oeffne(A); await p.waitForSelector("#members button");
  await p.evaluate(() => { window.__knopfVonA = document.querySelector("#members button"); });
  await zurListe();
  const mitglied = [], merke = (r) => { if (/mitglied_setzen/.test(r.url())) mitglied.push(r.postData()); };
  p.on("request", merke);
  const langsamB = new RegExp("/rest/v1/anlagen\\?.*id=eq\\." + bId);
  await p.route(langsamB, async (route) => { await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); });
  await p.tap(`.plant:has-text("${B}")`); await p.waitForSelector("#vPlant:not([hidden])");
  const waehrend = await p.evaluate(() => ({ name: document.getElementById("pName").textContent, members: document.getElementById("members").textContent, admin: document.getElementById("pAdmin").hidden, fern: document.getElementById("pFern").hidden }));
  ok("während B lädt: nichts von A sichtbar, Verwaltung und Fernwartung versteckt", !waehrend.name.includes(A) && waehrend.members === "" && waehrend.admin && waehrend.fern, JSON.stringify(waehrend));
  await p.evaluate(() => { document.getElementById("mEmail").value = "fremd@example.ch"; document.getElementById("fMember").requestSubmit(); });
  await p.waitForFunction((n) => document.querySelector("#pName").textContent === n, B, { timeout: 10000 });
  await p.unroute(langsamB);
  await p.waitForSelector("#members li");
  await p.evaluate(() => window.__knopfVonA.click());                 // alter Knopf «Entfernen» von A
  await p.waitForTimeout(800);
  p.off("request", merke);
  ok("kein Mitglied-Aufruf, solange B lädt oder mit einem Knopf von A", mitglied.length === 0, JSON.stringify(mitglied));
  ok("Zuordnungen unverändert", sql(`select count(*) from public.mitglieder where anlage_id = '${aId}'`) === "1" && sql(`select count(*) from public.mitglieder where anlage_id = '${bId}'`) === "0");
  await zurListe(); await oeffne(A);
  await pruefen("zwei Anlagen");
  fs.rmSync(piDirB, { recursive: true, force: true });

  // ---------------------------------------------------------------- Ablauf 7: Fernwartung auf dem Pi aus
  fs.writeFileSync(path.join(piDir, "config.toml"), datei().replace("fernwartung = true", "fernwartung = false"));
  piRunde(token);
  await p.tap("#back"); await p.waitForSelector(".plant"); await p.tap(".plant");
  await p.waitForFunction(() => /ausgeschaltet/.test(document.querySelector("#fernHinweis").textContent));
  ok("Fernwartung aus: Hinweis statt aktiver Knöpfe", (await p.isDisabled("#fernUpdate")) && (await p.isDisabled("#fernKonfigLaden")));
  r = await direkt("/rest/v1/rpc/befehl_anlegen", { p_anlage: aId, p_art: "update" });
  ok("Fernwartung aus: direkter Befehl abgelehnt", r.status >= 400 && /nicht eingeschaltet/.test(r.d.message), JSON.stringify(r));
  erwartet(/POST \/rest\/v1\/rpc\/befehl_anlegen/, "… als Fehlantwort gesehen");
  r = await direkt(`/rest/v1/anlagen_konfig?select=text&anlage_id=eq.${aId}`);
  ok("Fernwartung aus: keine Konfiguration mehr im Portal", r.status === 200 && r.d.length === 1 && r.d[0].text === "", JSON.stringify(r));
  await pruefen("Fernwartung aus");

  // ---------------------------------------------------------------- Sitzung abgelaufen: aufräumen wie beim Abmelden
  const reste = () => p.evaluate(() => ({ text: ["pName", "pMeta", "pState", "pNow", "pToday", "chDay", "chDays", "members", "plants", "fernBefehle", "who", "fernHinweis"].map((id) => document.getElementById(id).textContent.trim()).join(""),
    felder: ["email", "mEmail", "fernKonfig"].map((id) => document.getElementById(id).value).join(""), speicher: JSON.stringify(localStorage), fern: document.getElementById("pFern").hidden && document.getElementById("pAdmin").hidden }));
  await p.route("**/rest/v1/anlagen?*", (route) => route.fulfill({ status: 401, contentType: "application/json", body: '{"message":"JWT expired"}' }));
  await p.tap("#back"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.unroute("**/rest/v1/anlagen?*");
  erwartet(/^401 GET \/rest\/v1\/anlagen/, "abgelaufene Sitzung führt zur Anmeldung");
  let r2 = await reste();
  ok("abgelaufene Sitzung: nichts vom Konto bleibt im Dokument oder Speicher", r2.text === "" && r2.felder === "" && r2.speicher === "{}" && r2.fern, JSON.stringify(r2));

  // ---------------------------------------------------------------- Abmelden, während die Anlage noch lädt
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await p.route("**/rest/v1/anlagen?*id=eq*", async (route) => { await new Promise((res) => setTimeout(res, 2000)); await route.continue().catch(() => {}); });
  let spaet = 0;
  const zaehlen = (r) => { if (/\/rest\/v1\/anlagen\?.*id=eq/.test(r.url())) spaet++; };
  p.on("response", zaehlen);
  await p.tap(".plant"); await p.waitForSelector("#vPlant:not([hidden])");
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  ok("Abmelden kam vor der Antwort", spaet === 0);
  await p.waitForTimeout(3000);                      // die verspätete Antwort ist jetzt da
  p.off("response", zaehlen);
  ok("die verspätete Antwort ist nach dem Abmelden eingetroffen", spaet === 1, `(${spaet})`);
  await p.unroute("**/rest/v1/anlagen?*id=eq*");
  r2 = await reste();
  ok("Abmelden während des Ladens: verspätete Antwort trägt nichts mehr ein", r2.text === "" && r2.felder === "" && r2.speicher === "{}" && r2.fern, JSON.stringify(r2));
  ok("… und die Anmeldeansicht bleibt stehen", (await p.isVisible("#vLogin")) && (await p.isHidden("#vPlant")));
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));      // Abfragen nach dem Abmelden dürfen 401 erhalten

  // ---------------------------------------------------------------- Anlagedoku (E8)
  schritt = "Anlagedoku";
  const PDF = Buffer.from("%PDF-1.4\n% Solarmaa Test\n1 0 obj <<>> endobj\ntrailer <<>>\n%%EOF\n");
  const PNG = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
  const SVG = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"><script>window.xss = 1</script></svg>');
  const HTML = Buffer.from("<!doctype html><script>window.xss = 1</script>");
  const dokZeile = (titel) => p.locator("#dokListe li", { hasText: titel });
  const dokTitel = (titel) => p.locator("#dokListe button.dok-titel", { hasText: titel });
  const hochladen = async (datei, titel, sichtbar = "false") => {
    await p.setInputFiles("#dokDatei", datei);
    await p.fill("#dokNeuTitel", titel);
    await p.selectOption("#dokNeuSichtbar", sichtbar);
    await p.tap("#dokHochladen");
  };
  const dokFehlerText = async (muster) => {
    await p.waitForFunction((m) => { const e = document.getElementById("dokErr"); return e.checkVisibility() && new RegExp(m).test(e.textContent); }, muster.source, { timeout: 10000 });
    return true;
  };
  // Aufruf an der Seite vorbei mit der Sitzung des angemeldeten Kontos, Antwort als Text (Storage)
  const roh = (pfad, opt = {}) => p.evaluate(async ([pfad_, opt_]) => {
    const s = JSON.parse(localStorage.getItem("sm_portal"));
    const r = await fetch(window.PORTAL.url + pfad_, { method: opt_.method || "GET", body: opt_.body, headers: { apikey: window.PORTAL.key, Authorization: `Bearer ${s.access}`, ...(opt_.headers || {}) } });
    return { status: r.status, text: await r.text() };
  }, [pfad, opt]);
  const dokAnfragen = [];
  const dokMit = (r) => { if (/rpc\/dokument_|\/storage\/v1\//.test(r.url())) dokAnfragen.push(`${r.method()} ${new URL(r.url()).pathname.replace(/[0-9a-f-]{36}/g, "ID")}`); };
  p.on("request", dokMit);

  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await oeffne(A); await p.waitForSelector("#pDoku:not([hidden])");
  await p.waitForSelector("#dokHinweis:not([hidden])");
  ok("Solarmaa ohne Zwei-Faktor: Hinweis in der Karte Dokumente", /Zwei-Faktor/.test(await p.textContent("#dokHinweis")));
  ok("Standard beim Hochladen: nur Solarmaa, Hinweis zu Passwörtern und GPS", (await p.inputValue("#dokNeuSichtbar")) === "false" && /Passwörter.*GPS/.test(await p.textContent("#fDok")));
  await hochladen({ name: "Schema.pdf", mimeType: "application/pdf", buffer: PDF }, "Schema");
  await dokFehlerText(/Zwei-Faktor-Anmeldung nötig/);
  ok("ohne Zwei-Faktor: Hochladen abgelehnt mit Zwei-Faktor-Hinweis", true);
  erwartet(/^403 POST \/rest\/v1\/rpc\/dokument_anlegen/, "… von der Datenbank abgelehnt");
  ok("… nichts angelegt, nichts hochgeladen", sql("select count(*) from public.dokumente") === "0" && !dokAnfragen.some((a) => /storage/.test(a)));
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  await p.waitForFunction(() => document.getElementById("dokHinweis").hidden && /Noch keine Dokumente/.test(document.getElementById("dokListe").textContent));
  ok("nach Zwei-Faktor: Hinweis weg, Liste neu geladen", true);

  // SVG und HTML: im Browser (Inhalt geprüft, nicht Endung), per RPC und per Storage abgewiesen
  for (const [datei, was] of [[{ name: "bild.svg", mimeType: "image/svg+xml", buffer: SVG }, "SVG"], [{ name: "seite.html", mimeType: "text/html", buffer: HTML }, "HTML"],
    [{ name: "getarnt.png", mimeType: "image/png", buffer: HTML }, "HTML mit Endung .png"]]) {
    dokAnfragen.length = 0;
    await hochladen(datei, was);
    await dokFehlerText(/Nur PDF, JPEG, PNG oder WebP/);
    ok(`${was} im Browser abgewiesen, ohne Anfrage`, dokAnfragen.length === 0, JSON.stringify(dokAnfragen));
  }
  r = await direkt("/rest/v1/rpc/dokument_anlegen", { p_anlage: aId, p_titel: "x", p_kategorie: "foto", p_dateiname: "x.svg", p_typ: "image/svg+xml", p_groesse: 10 });
  ok("SVG per RPC abgelehnt", r.status === 400 && /Nur PDF/.test(r.d.message), JSON.stringify(r));
  erwartet(/^400 POST \/rest\/v1\/rpc\/dokument_anlegen/, "… als Fehlantwort gesehen");
  const resv = (await direkt("/rest/v1/rpc/dokument_anlegen", { p_anlage: aId, p_titel: "Reserviert", p_kategorie: "foto", p_dateiname: "x.png", p_typ: "image/png", p_groesse: 100 })).d;
  for (const [typ, inhalt] of [["image/svg+xml", SVG], ["text/html", HTML]]) {
    const rr = await roh(`/storage/v1/object/anlagedoku/${resv.pfad}`, { method: "POST", body: inhalt.toString(), headers: { "Content-Type": typ, "x-upsert": "false" } });
    ok(`${typ} per Storage-POST auf reservierten Pfad abgewiesen`, rr.status === 400 && /"415"/.test(rr.text), JSON.stringify(rr));
    erwartet(/^400 POST \/storage\/v1\/object\/anlagedoku\//, "… als Fehlantwort gesehen");
  }
  ok("… nichts im Bucket", sql(`select count(*) from storage.objects where name = '${resv.pfad}'`) === "0");
  sql("delete from public.dokumente where titel = 'Reserviert'");

  // PDF «nur Solarmaa» und PNG «auch für Kunde»
  dokAnfragen.length = 0;
  await hochladen({ name: "Schema Haus:1?.pdf", mimeType: "application/pdf", buffer: PDF }, "Prinzipschema");
  await dokZeile("Prinzipschema").waitFor();
  ok("Hochladen: anlegen, Datei senden, fertigstellen", JSON.stringify(dokAnfragen) === JSON.stringify(["POST /rest/v1/rpc/dokument_anlegen", "POST /storage/v1/object/anlagedoku/ID/ID.pdf", "POST /rest/v1/rpc/dokument_fertig"]), JSON.stringify(dokAnfragen));
  ok("… Meldung und leeres Formular", /hochgeladen/.test(await p.textContent("#dokMsg")) && (await p.inputValue("#dokNeuTitel")) === "" && (await p.inputValue("#dokNeuSichtbar")) === "false");
  await hochladen({ name: "Dach.png", mimeType: "image/png", buffer: PNG }, "Foto Dach", "true");
  await dokZeile("Foto Dach").waitFor();
  ok("PDF: Pill «nur Solarmaa»", /nur Solarmaa/.test(await dokZeile("Prinzipschema").textContent()));
  ok("PNG: Pill «für Kunde»", /für Kunde/.test(await dokZeile("Foto Dach").textContent()));
  ok("in der Datenbank: beide fertig, Grösse aus dem Speicher",
    sql("select string_agg(titel || ':' || status || ':' || groesse || ':' || sichtbar_kunde, ',' order by titel) from public.dokumente") === `Foto Dach:fertig:${PNG.length}:true,Prinzipschema:fertig:${PDF.length}:false`);
  const pngPfad = sql("select pfad from public.dokumente where titel = 'Foto Dach'"), pdfPfad = sql("select pfad from public.dokumente where titel = 'Prinzipschema'");
  await dokTitel("Foto Dach").tap();
  await p.waitForFunction(() => { const i = document.getElementById("dokBild"); return !i.hidden && i.complete && i.naturalWidth > 0; });
  ok("PNG-Vorschau aus einer Blob-Adresse", (await p.getAttribute("#dokBild", "src")).startsWith("blob:"));
  await pruefen("Dokument mit Vorschau");
  await dokTitel("Prinzipschema").tap();
  ok("PDF: keine Vorschau, Bild der vorherigen Auswahl entfernt", (await p.isHidden("#dokBild")) && (await p.getAttribute("#dokBild", "src")) === null);
  const [dl] = await Promise.all([p.waitForEvent("download"), p.tap("#dokLaden")]);
  ok("Herunterladen: gleiche Bytes", fs.readFileSync(await dl.path()).equals(PDF));
  ok("Herunterladen: bereinigter Dateiname", dl.suggestedFilename() === "Schema Haus_1_.pdf", dl.suggestedFilename());
  ok("Herunterladen: keine neue Seite, kein iframe/object/embed", ctx.pages().length === 1 && (await p.locator("iframe, object, embed").count()) === 0 && new URL(p.url()).pathname === "/");
  // umbenennen, Sichtbarkeit wechseln
  await p.fill("#dokTitel", "Prinzipschema Haus"); await p.selectOption("#dokSichtbar", "true"); await p.tap("#dokSpeichern");
  await p.waitForFunction(() => /Prinzipschema Haus.*für Kunde/s.test(document.getElementById("dokListe").textContent));
  ok("umbenannt und für Kunde freigegeben", sql("select titel || ':' || sichtbar_kunde from public.dokumente where pfad = '" + pdfPfad + "'") === "Prinzipschema Haus:true");
  await p.selectOption("#dokSichtbar", "false"); await p.tap("#dokSpeichern");
  await p.waitForFunction(() => [...document.querySelectorAll("#dokListe li")].some((li) => /Prinzipschema Haus/.test(li.textContent) && /nur Solarmaa/.test(li.textContent)));
  ok("wieder «nur Solarmaa»", sql("select sichtbar_kunde from public.dokumente where pfad = '" + pdfPfad + "'") === "f");
  await pruefen("Dokument bearbeiten");
  // Lange Liste (Handy): das geöffnete Detail kommt in den Sichtbereich und erhält den Fokus
  sql(`insert into public.dokumente (anlage_id, pfad, titel, dateiname, typ, groesse, status) select '${aId}', '${aId}/' || gen_random_uuid() || '.pdf', 'Fuellung ' || i, 'f.pdf', 'application/pdf', 10, 'fertig' from generate_series(1, 15) i`);
  await zurListe(); await oeffne(A); await dokTitel("Fuellung 15").waitFor();
  await p.evaluate(() => window.scrollTo(0, 0));
  await p.locator("#dokListe button.dok-titel").first().tap();
  await p.waitForFunction(() => { const r = document.getElementById("dokDetail").getBoundingClientRect(); return r.top >= 0 && r.top < innerHeight - 40; }, null, { timeout: 5000 });
  ok("lange Liste: Detail im Sichtbereich", true);
  ok("… und mit Fokus", (await p.evaluate(() => document.activeElement && document.activeElement.id)) === "dokDetail");
  await p.tap("#dokZu");
  sql("delete from public.dokumente where titel like 'Fuellung %'");
  await zurListe(); await oeffne(A); await dokTitel("Foto Dach").waitFor();
  // «Herunterladen», während die Vorschau noch lädt: beide kommen an
  const bildLangsam = /\/storage\/v1\/object\/authenticated\/anlagedoku\//;
  await p.route(bildLangsam, async (route) => { await new Promise((res) => setTimeout(res, 1500)); await route.continue().catch(() => {}); });
  await dokTitel("Foto Dach").tap();
  const [dlBild] = await Promise.all([p.waitForEvent("download", { timeout: 10000 }), p.tap("#dokLaden")]);
  await p.waitForFunction(() => { const i = document.getElementById("dokBild"); return !i.hidden && i.complete && i.naturalWidth > 0; }, null, { timeout: 10000 });
  await p.unroute(bildLangsam);
  ok("Herunterladen während der Vorschau: Vorschau erscheint, Datei mit gleichen Bytes", fs.readFileSync(await dlBild.path()).equals(PNG) && dlBild.suggestedFilename() === "Dach.png", dlBild.suggestedFilename());
  await p.tap("#dokZu");

  // Abgebrochenes Hochladen: Eintrag «unvollständig», Fertigstellen scheitert, Löschen geht
  await p.route("**/storage/v1/object/anlagedoku/**", (route) => (route.request().method() === "POST" ? route.abort() : route.continue()));
  await hochladen({ name: "Abbruch.pdf", mimeType: "application/pdf", buffer: PDF }, "Abbruch");
  await dokFehlerText(/nicht angenommen.*unvollständig/);
  await p.unroute("**/storage/v1/object/anlagedoku/**");
  await p.waitForFunction(() => [...document.querySelectorAll("#dokListe li")].some((li) => /Abbruch/.test(li.textContent) && /unvollständig/.test(li.textContent)));
  ok("abgebrochenes Hochladen: Eintrag «unvollständig»", sql("select status from public.dokumente where titel = 'Abbruch'") === "hochladen");
  await dokTitel("Abbruch").tap();
  ok("unvollständig: Fertigstellen und Löschen angeboten, kein Herunterladen", (await p.isVisible("#dokFertig")) && (await p.isVisible("#dokLoeschen")) && (await p.isHidden("#dokLaden")));
  await p.tap("#dokFertig");
  await dokFehlerText(/Datei fehlt/);
  ok("Fertigstellen ohne Datei: Meldung", true);
  erwartet(/^400 POST \/rest\/v1\/rpc\/dokument_fertig/, "… von der Datenbank abgelehnt");
  await dokTitel("Abbruch").tap();
  await zweimal("#dokLoeschen");
  await p.waitForFunction(() => !/Abbruch/.test(document.getElementById("dokListe").textContent));
  ok("unvollständiger Eintrag gelöscht", sql("select count(*) from public.dokumente where titel = 'Abbruch'") === "0");

  // Löschen eines fertigen Dokuments: erst beim zweiten Tippen
  await hochladen({ name: "weg.pdf", mimeType: "application/pdf", buffer: PDF }, "Loeschtest");
  await dokZeile("Loeschtest").waitFor();
  const wegPfad = sql("select pfad from public.dokumente where titel = 'Loeschtest'");
  await dokTitel("Loeschtest").tap();
  await p.tap("#dokLoeschen"); await p.waitForTimeout(500);
  ok("einmal tippen fragt nur nach", /Wirklich/.test(await p.textContent("#dokLoeschen")) && sql("select status from public.dokumente where titel = 'Loeschtest'") === "fertig");
  dokAnfragen.length = 0;
  await p.tap("#dokLoeschen");
  await p.waitForFunction(() => !/Loeschtest/.test(document.getElementById("dokListe").textContent));
  ok("zweites Tippen löscht Zeile und Datei", sql("select count(*) from public.dokumente where titel = 'Loeschtest'") === "0" && sql(`select count(*) from storage.objects where name = '${wegPfad}'`) === "0");
  ok("… in der Reihenfolge beginnen, Datei, Zeile", JSON.stringify(dokAnfragen) === JSON.stringify(["POST /rest/v1/rpc/dokument_loeschen_beginnen", "DELETE /storage/v1/object/anlagedoku", "POST /rest/v1/rpc/dokument_loeschen"]), JSON.stringify(dokAnfragen));
  ok("… Detail geschlossen, Rückfrage zurückgesetzt", (await p.isHidden("#dokDetail")) && (await p.textContent("#dokLoeschen")) === "Löschen");

  // Wettläufe: verspätete Liste von A erscheint nie bei B
  const langsamDok = new RegExp("/rest/v1/dokumente\\?.*" + aId);
  await p.route(langsamDok, async (route) => { await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); });
  await zurListe(); await oeffne(A); await zurListe(); await oeffne(B);
  await p.waitForFunction(() => /Noch keine Dokumente/.test(document.getElementById("dokListe").textContent));
  await p.waitForTimeout(3000);                      // die verspätete Liste von A ist jetzt da
  await p.unroute(langsamDok);
  ok("verspätete Dokumentliste von A erscheint nicht bei B", !/Prinzipschema|Foto Dach/.test(await p.textContent("#dokListe")) && (await p.textContent("#pName")) === B);
  // Datenbank ohne Anlagedoku (Tabelle fehlt): nur die Karte fällt aus
  await p.route(/\/rest\/v1\/dokumente\?/, (route) => route.fulfill({ status: 404, contentType: "application/json", body: '{"code":"42P01","message":"relation \\"public.dokumente\\" does not exist"}' }));
  await zurListe(); await oeffne(A);
  await p.waitForFunction(() => /nicht verfügbar/.test(document.getElementById("dokHinweis").textContent));
  ok("Tabelle fehlt: «Dokumente nicht verfügbar», kein Formular, Rest der Anlage intakt",
    (await p.isVisible("#pDoku")) && (await p.isHidden("#fDok")) && (await p.isHidden("#dokErr")) && (await p.locator("#pNow .tile").count()) > 0 && (await p.isVisible("#pFern")));
  await p.unroute(/\/rest\/v1\/dokumente\?/);
  erwartet(/^404 GET \/rest\/v1\/dokumente/, "… die Abfrage lieferte wirklich 404");
  // Bild von A lädt noch, Wechsel zu B: nichts davon bei B
  await zurListe(); await oeffne(A); await dokTitel("Foto Dach").waitFor();
  const langsamDatei = /\/storage\/v1\/object\/authenticated\/anlagedoku\//;
  let dateiAntworten = 0;
  const zaehleDatei = (resp) => { if (langsamDatei.test(resp.url())) dateiAntworten++; };
  p.on("response", zaehleDatei);
  await p.route(langsamDatei, async (route) => { await new Promise((res) => setTimeout(res, 2000)); await route.continue().catch(() => {}); });
  await dokTitel("Foto Dach").tap();
  await zurListe(); await oeffne(B);
  await p.waitForTimeout(2800);
  ok("Bild von A lädt, Wechsel zu B: kein Bild, kein Detail bei B", (await p.getAttribute("#dokBild", "src")) === null && (await p.isHidden("#dokDetail")));
  // Abmelden, während ein Bild lädt
  await zurListe(); await oeffne(A); await dokTitel("Foto Dach").waitFor();
  dateiAntworten = 0;
  await dokTitel("Foto Dach").tap();
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(2800);
  await p.unroute(langsamDatei);
  p.off("response", zaehleDatei);
  const dokRest = () => p.evaluate(() => ({ bild: document.getElementById("dokBild").getAttribute("src"), link: document.getElementById("dokLink").getAttribute("href"),
    liste: document.getElementById("dokListe").textContent, detail: document.getElementById("dokDetail").hidden, karte: document.getElementById("pDoku").hidden,
    html: document.documentElement.outerHTML, felder: ["dokTitel", "dokNeuTitel", "dokDatei"].map((id) => document.getElementById(id).value).join("") }));
  let dr = await dokRest();
  ok("Abmelden während ein Bild lädt: kein Bild, keine Liste, keine Blob-Adresse",
    dr.bild === null && dr.link === null && dr.liste === "" && dr.detail && dr.karte && !/blob:|Foto Dach|Prinzipschema/.test(dr.html) && dr.felder === "", JSON.stringify({ ...dr, html: undefined }));
  // Abmelden während des Hochladens: kein dokument_fertig danach
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await oeffne(A); await p.waitForSelector("#fMfa:not([hidden])");
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  await dokTitel("Foto Dach").waitFor();
  const langsamHoch = /\/storage\/v1\/object\/anlagedoku\//;
  let hochGesehen = false;
  await p.route(langsamHoch, async (route) => { hochGesehen = true; await new Promise((res) => setTimeout(res, 2000)); await route.continue().catch(() => {}); });
  dokAnfragen.length = 0;
  await hochladen({ name: "spaet.pdf", mimeType: "application/pdf", buffer: PDF }, "Abmelden beim Hochladen");
  for (let i = 0; i < 50 && !hochGesehen; i++) await p.waitForTimeout(100);
  ok("das Hochladen läuft", hochGesehen);
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(3000);
  await p.unroute(langsamHoch);
  ok("Abmelden während des Hochladens: kein dokument_fertig", !dokAnfragen.some((a) => /dokument_fertig/.test(a)), JSON.stringify(dokAnfragen));
  ok("… Eintrag bleibt «unvollständig», keine Datei", sql("select status from public.dokumente where titel = 'Abmelden beim Hochladen'") === "hochladen"
    && sql("select count(*) from storage.objects o join public.dokumente d on d.pfad = o.name where d.titel = 'Abmelden beim Hochladen'") === "0");
  dr = await dokRest();
  ok("… nichts von den Dokumenten im Dokument", dr.liste === "" && dr.karte && dr.felder === "" && !/Foto Dach|Abmelden beim Hochladen/.test(dr.html));
  sql("delete from public.dokumente where titel = 'Abmelden beim Hochladen'");
  p.off("request", dokMit);
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));

  // ---------------------------------------------------------------- Ablauf 3: Kunde und fremdes Konto
  for (const [mail, wer] of [["kunde@example.ch", "Kunde"], ["fremd@example.ch", "Fremder"]]) {
    await anmelden(mail);
    if (wer === "Kunde") { await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(500); } else await p.waitForSelector("#empty:not([hidden])");
    ok(`${wer}: Fernwartung und Verwaltung unsichtbar`, (await p.isHidden("#pFern")) && (await p.isHidden("#pAdmin")) && (await p.isHidden("#addOpen")));
    r = await direkt(`/rest/v1/befehle?select=id,art,status,ergebnis&anlage_id=eq.${aId}`);
    ok(`${wer}: sieht keine Befehle`, r.status === 200 && r.d.length === 0, JSON.stringify(r));
    r = await direkt(`/rest/v1/anlagen_konfig?select=text&anlage_id=eq.${aId}`);
    ok(`${wer}: sieht keine Konfiguration`, r.status === 200 && r.d.length === 0, JSON.stringify(r));
    r = await direkt("/rest/v1/rpc/befehl_anlegen", { p_anlage: aId, p_art: "update" });
    ok(`${wer}: kann keinen Befehl anlegen`, r.status === 403, JSON.stringify(r));
    erwartet(/^403 POST \/rest\/v1\/rpc\/befehl_anlegen/, `${wer}: Befehl abgelehnt`);
    r = await direkt("/rest/v1/rpc/anlage_loeschen", { p_anlage: aId });
    ok(`${wer}: kann keine Anlage löschen`, r.status === 403, JSON.stringify(r));
    erwartet(/^403 POST \/rest\/v1\/rpc\/anlage_loeschen/, `${wer}: Löschen abgelehnt`);
    // Anlagedoku: Kunde sieht nur das Freigegebene, Fremder nichts
    let rr = await roh(`/storage/v1/object/authenticated/anlagedoku/${pdfPfad}`);
    ok(`${wer}: internes Dokument per Storage nicht abrufbar`, rr.status === 400 && /"404"/.test(rr.text), JSON.stringify(rr));
    erwartet(/^400 GET \/storage\/v1\/object\/authenticated\/anlagedoku\//, `${wer}: Abruf abgelehnt`);
    rr = await roh(`/storage/v1/object/public/anlagedoku/${pngPfad}`);
    ok(`${wer}: kein öffentlicher Abruf`, rr.status === 400, JSON.stringify(rr));
    erwartet(/^400 GET \/storage\/v1\/object\/public\//, `${wer}: öffentlicher Abruf abgelehnt`);
    r = await direkt("/rest/v1/rpc/dokument_aendern", { p_id: sql(`select id from public.dokumente where pfad = '${pdfPfad}'`), p_sichtbar: true });
    ok(`${wer}: kann keine Freigabe setzen`, r.status === 403, JSON.stringify(r));
    erwartet(/^403 POST \/rest\/v1\/rpc\/dokument_aendern/, `${wer}: Freigabe abgelehnt`);
    if (wer === "Kunde") {
      await p.waitForSelector("#pDoku:not([hidden])");
      const liste = await p.textContent("#dokListe");
      ok("Kunde: sieht nur das freigegebene Dokument, ohne Formular und Bearbeiten", /Foto Dach/.test(liste) && !/Prinzipschema/.test(liste)
        && (await p.isHidden("#fDok")) && !/nur Solarmaa|für Kunde/.test(liste));
      await dokTitel("Foto Dach").tap();
      await p.waitForFunction(() => { const i = document.getElementById("dokBild"); return !i.hidden && i.complete && i.naturalWidth > 0; });
      ok("Kunde: Vorschau des freigegebenen Bildes, nichts zum Bearbeiten", await p.isHidden("#dokBearbeiten"));
      await pruefen("Kunde mit Dokument");
      // Solarmaa nimmt die Freigabe zurück, während der Kunde die Liste offen hat
      await p.tap("#dokZu");
      sql(`update public.dokumente set sichtbar_kunde = false where pfad = '${pngPfad}'`);
      await dokTitel("Foto Dach").tap();
      await dokFehlerText(/nicht mehr freigegeben/);
      ok("Kunde: nach dem Wechsel auf «nur Solarmaa» scheitert der Abruf", (await p.getAttribute("#dokBild", "src")) === null);
      erwartet(/^400 GET \/storage\/v1\/object\/authenticated\/anlagedoku\//, "Kunde: Abruf nach Rücknahme abgelehnt");
      await p.waitForFunction(() => !/Foto Dach/.test(document.getElementById("dokListe").textContent));
      ok("… das Dokument verschwindet aus der Liste, die Meldung bleibt sichtbar", await p.isVisible("#dokErr"));
      sql(`update public.dokumente set sichtbar_kunde = true where pfad = '${pngPfad}'`);
      await p.tap("#back"); await dokTitel("Foto Dach").tap();          // eine Anlage: öffnet sich von selbst wieder
      await p.waitForFunction(() => { const i = document.getElementById("dokBild"); return !i.hidden && i.complete && i.naturalWidth > 0; });
      await p.evaluate(() => { window.__dokBlob = document.getElementById("dokBild").src; });
    } else {
      ok("Fremder: keine Karte Dokumente", await p.isHidden("#pDoku"));
      r = await direkt(`/rest/v1/dokumente?select=id,titel&anlage_id=eq.${aId}`);
      ok("Fremder: sieht keine Dokumente", r.status === 200 && r.d.length === 0, JSON.stringify(r));
      rr = await roh(`/storage/v1/object/authenticated/anlagedoku/${pngPfad}`);
      ok("Fremder: freigegebenes Bild einer fremden Anlage nicht abrufbar", rr.status === 400, JSON.stringify(rr));
      erwartet(/^400 GET \/storage\/v1\/object\/authenticated\/anlagedoku\//, "Fremder: Abruf abgelehnt");
    }
    await pruefen(`Ansicht ${wer}`);
    await abmelden();
    if (wer === "Kunde") {
      const z = await p.evaluate(async () => {
        // als Bild laden (fetch auf blob: verbietet die CSP): freigegebene Adresse liefert einen Fehler
        const lesbar = await new Promise((res) => { const i = new Image(); i.onload = () => res(true); i.onerror = () => res(false); i.src = window.__dokBlob; });
        return { src: document.getElementById("dokBild").getAttribute("src"), html: document.documentElement.outerHTML, lesbar };
      });
      ok("Kunde abgemeldet: Bild entfernt, Blob-Adresse freigegeben", z.src === null && !/blob:|Foto Dach/.test(z.html) && !z.lesbar, JSON.stringify({ src: z.src, lesbar: z.lesbar }));
    }
  }
  ok("beide Anlagen bestehen noch", sql("select count(*) from public.anlagen") === "2");
  await wieFrisch("nach dem Abmelden eines Kunden");

  // ---------------------------------------------------------------- Neuer Pi-Token: nie verloren, nie nach dem Abmelden
  const hashA = () => sql(`select token_hash from public.anlagen where id = '${aId}'`);
  const tokenPasst = (t) => sql(`select token_hash = encode(sha256(convert_to('${t}', 'UTF8')), 'hex') from public.anlagen where id = '${aId}'`) === "t";
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await oeffne(A); await p.waitForSelector("#fMfa:not([hidden])");
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  const liste = /\/rest\/v1\/anlagen\?.*order=name/;
  await p.route(liste, (route) => route.fulfill({ status: 503, contentType: "application/json", body: '{"message":"nicht verfügbar"}' }));
  await zweimal("#tokenNew");
  await p.waitForSelector("#tokenBox:not([hidden])");
  const tok2 = ((await p.textContent("#tokenText")).match(/token = "([0-9a-f]+)"/) || [])[1] || "";
  ok("Liste nicht ladbar: der neue Token wird trotzdem angezeigt", tok2 && tokenPasst(tok2));
  await p.waitForSelector("#listErr:not([hidden])");
  ok("… mit Hinweis, dass die Liste nicht neu geladen wurde", /konnte nicht neu geladen werden/.test(await p.textContent("#listErr")));
  await p.tap("#tokenClose");
  await p.tap("#addOpen"); await p.fill("#aName", "Liste kaputt"); await p.tap("#fAdd button[type=submit]");
  await p.waitForSelector("#tokenBox:not([hidden])");
  const tok3 = ((await p.textContent("#tokenText")).match(/token = "([0-9a-f]+)"/) || [])[1] || "";
  ok("Anlage hinzufügen bei kaputter Liste: Token angezeigt, Hinweis sichtbar", tok3.length >= 40 && (await p.isVisible("#listErr")));
  sql("delete from public.anlagen where name = 'Liste kaputt'");
  await p.unroute(liste);
  ok("… und die Liste lieferte wirklich einen Fehler", antworten.some((a) => /^503 GET \/rest\/v1\/anlagen/.test(a)));
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^503 /.test(a)));
  await p.tap("#tokenClose");
  await oeffne(A); await p.waitForSelector("#members li");
  const vorherA = hashA();
  await p.route(liste, async (route) => { await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); });
  await p.tap("#tokenNew");
  const tokenAntwort = p.waitForResponse((r) => /anlage_token_neu/.test(r.url()));
  await p.tap("#tokenNew"); await tokenAntwort;
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(3500);                      // die verspätete Liste ist jetzt da
  await p.unroute(liste);
  const ohneToken = async (wo) => {
    const z = await p.evaluate(() => ({ box: document.getElementById("tokenBox").hidden, text: document.getElementById("tokenText").textContent, html: document.documentElement.outerHTML }));
    ok(`${wo}: kein Pi-Token im Dokument`, z.box && z.text === "" && !/token = "[0-9a-f]{20,}"/.test(z.html), JSON.stringify([z.box, z.text]));
  };
  ok("der Token wurde wirklich erneuert", hashA() !== vorherA);
  await ohneToken("Abmelden während die Liste lädt");
  await anmelden("kunde@example.ch"); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(500);
  await ohneToken("nächstes Konto im selben Browser");
  await abmelden();
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));

  // ================================================================ Stufe 4, Schritt 0: Zwei-Faktor in der Anlagenliste
  schritt = "Zwei-Faktor in der Liste";
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await p.waitForSelector("#fListMfa:not([hidden])");
  ok("Liste (Solarmaa ohne Zwei-Faktor): Code-Feld statt Bestätigung", (await p.isHidden("#listMfaOk")) && (await p.isHidden("#listMfaNeu")));
  await pruefen("Liste mit Zwei-Faktor-Feld");
  await p.fill("#listMfaCode", "111111"); await p.tap("#fListMfa button[type=submit]");
  await p.waitForSelector("#listMfaErr:not([hidden])");
  ok("Liste: falscher Code mit Meldung, Feld leer", /Code falsch/.test(await p.textContent("#listMfaErr")) && (await p.inputValue("#listMfaCode")) === "");
  erwartet(/^422 POST \/auth\/v1\/factors\/.+\/verify/, "… falscher Code abgelehnt");
  await p.fill("#listMfaCode", "424242"); await p.tap("#fListMfa button[type=submit]");
  await p.waitForSelector("#listMfaOk:not([hidden])");
  ok("Liste: Zwei-Faktor bestätigt, Formular weg, Meldung weg", (await p.isHidden("#fListMfa")) && (await p.isHidden("#listMfaErr")));
  await oeffne(A); await p.waitForSelector("#mfaOk:not([hidden])");
  ok("danach in der Anlage: Fernwartung ohne weiteren Code", (await p.isHidden("#fMfa")) && !/Zwei-Faktor/.test(await p.textContent("#fernHinweis")));
  await zurListe();
  ok("zurück in der Liste: weiterhin bestätigt", await p.isVisible("#listMfaOk"));
  await pruefen("Liste mit bestätigtem Zwei-Faktor");
  await abmelden();
  await wieFrisch("nach dem Abmelden aus der Liste mit Zwei-Faktor");
  ok("nach dem Abmelden: Code-Feld leer", (await p.inputValue("#listMfaCode")) === "");
  await anmelden("kunde@example.ch"); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(500);
  ok("Kunde: kein Zwei-Faktor-Feld in der Liste", await p.isHidden("#listMfa"));
  await abmelden();

  // ================================================================ Stufe 4, Teil 1: Geräte im Portal
  schritt = "Geräte im Portal";
  const G = "Geraete-Anlage";
  const tokG = JSON.parse(sql(`select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false); select public.anlage_anlegen('${G}')`).split("\n").pop()).token;
  const gId = sql(`select id from public.anlagen where name = '${G}'`);
  const melden = (daten) => sql(`select public.pi_melden('${tokG}', '${JSON.stringify(daten).replace(/'/g, "''")}')`);
  const LANG = "WallboxCarportMitSehrLangemNamenOhneLeerzeichen123456789012";
  melden({ version: "1.6.0", status: "ok", fernwartung: false,
    live: { pv_w: 6200, load_w: 5400, grid_w: -800, battery_w: null, soc: null, verbraucher: [
      { name: "Wallbox Garage", art: "wallbox", w: 3680, status: "verbunden", laedt: true, sitzung_wh: 5300 },
      { name: LANG, art: "wallbox", w: null, status: "keine Daten" },
      { name: '<img src=x onerror="window.xss = 1">Pumpe', art: "geraet", w: 850, relais: true },
      { name: "Steckdose", art: "geraet", w: null, status: "keine Daten" }] },
    heute: { day: sql("select to_char(now(), 'YYYY-MM-DD')"), pv_wh: 20000, load_wh: 15000, import_wh: 1000, export_wh: 6000, charge_wh: 0, discharge_wh: 0, ev_wh: 5000 } });
  // Verlauf der letzten zwei Stunden (nur heute), Auto mit Werten
  sql(`insert into public.messwerte (anlage_id, ts, pv_w, load_w, ev_w) select '${gId}', ts, 5000, 4000, case when i % 2 = 0 then 3600 end
       from (select i, to_timestamp(floor(extract(epoch from now()) / 300) * 300) - i * interval '5 minutes' as ts from generate_series(1, 24) i) x
       where ts >= date_trunc('day', now()) on conflict do nothing`);
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await oeffne(G); await p.waitForSelector("#pNow .tile.ev");
  const kacheln = async (wo) => p.$$eval(`${wo} .tile`, (ts) => ts.map((t) => [...t.children].map((c) => c.textContent.trim()).join(" ").replace(/[’']/g, "'")));
  let jetzt = await kacheln("#pNow");
  ok("zwei Wallboxen: je eine Kachel mit Name, Leistung und Status", jetzt.includes("Wallbox Garage 3.7 kW lädt") && jetzt.includes(`${LANG} – keine Daten`), JSON.stringify(jetzt));
  ok("… keine Kachel «Auto» und keine Batterie", !jetzt.some((t) => /^Auto|^Batterie/.test(t)), JSON.stringify(jetzt));
  ok("weitere Verbraucher: Name als Text, Leistung, «–» ohne Wert",
    (await p.isVisible("#pVerbrBox")) && JSON.stringify(await p.$$eval("#pVerbr li", (ls) => ls.map((l) => l.textContent))) === JSON.stringify(['<img src=x onerror="window.xss = 1">Pumpe850 W', "Steckdose–"]));
  ok("… HTML im Namen wird nicht ausgeführt", (await p.locator("#pVerbr img, #pNow img").count()) === 0 && (await p.evaluate(() => window.xss)) === undefined);
  let heute = await kacheln("#pToday");
  ok("heute: «davon Auto», ohne Batterie keine Batterie-Kacheln", heute.includes("davon Auto 5.0 kWh") && !heute.some((t) => /Batterie/.test(t)), JSON.stringify(heute));
  ok("Tagesverlauf: Auto als Linie, Legende sichtbar, kein Batterie-Diagramm",
    (await p.locator("#chDay path.ev-l").count()) === 1 && (await p.isVisible("#lgEv")) && (await p.isHidden("#batBox")));
  await pruefen("Geräte: zwei Wallboxen, ohne Batterie");

  // eine Wallbox und eine Batterie mit geschätztem Ladestand
  melden({ version: "1.6.0", status: "ok",
    live: { pv_w: 3000, load_w: 2500, grid_w: 0, battery_w: -1200, soc: 55, soc_geschaetzt: true, verbraucher: [{ name: "Wallbox Garage", art: "wallbox", w: 0, status: "verbunden", laedt: false }] },
    heute: { day: sql("select to_char(now(), 'YYYY-MM-DD')"), pv_wh: 20000, load_wh: 15000, import_wh: 1000, export_wh: 6000, charge_wh: 3000, discharge_wh: 1500, ev_wh: 0 } });
  await zurListe(); await oeffne(G); await p.waitForSelector("#pNow .tile.bat");
  jetzt = await kacheln("#pNow");
  ok("eine Wallbox: Kachel «Auto» wie bisher; Batterie mit «ca.»", jetzt.includes("Auto 0 W verbunden") && jetzt.includes("Batterie ca. 55 % lädt 1.2 kW"), JSON.stringify(jetzt));
  ok("keine weiteren Verbraucher: Liste versteckt", await p.isHidden("#pVerbrBox"));
  heute = await kacheln("#pToday");
  ok("heute: Batterie geladen und entladen, ohne Auto-Energie kein «davon Auto»",
    heute.includes("Batterie geladen 3.0 kWh") && heute.includes("Batterie entladen 1.5 kWh") && !heute.some((t) => /davon Auto/.test(t)), JSON.stringify(heute));
  await p.waitForSelector("#batBox:not([hidden])");
  ok("Batterie-Diagramm mit Ladestand und Leistung", (await p.locator("#chBat path.soc-l").count()) === 1 && (await p.locator("#chBat path.bat-l").count()) === 1);
  await pruefen("Geräte: eine Wallbox, Batterie");
  await p.setViewportSize({ width: 320, height: 640 });                // kleinstes übliches Handy
  await zurListe(); await oeffne(G); await p.waitForSelector("#batBox:not([hidden])");
  await pruefen("Geräte bei 320 px Breite");
  await p.setViewportSize(devices["iPhone 13"].viewport);
  await p.waitForTimeout(600);                       // das Neuzeichnen nach der Grössenänderung ist durch

  // Seite vor der Datenbank: Spalte ev_w fehlt -> 400, Verlauf ohne die neuen Werte
  sql("alter table public.messwerte drop column ev_w");
  const mwAbfragen = [];
  const mwMit = (r) => { if (/\/rest\/v1\/messwerte\?/.test(r.url())) mwAbfragen.push(decodeURIComponent(new URL(r.url()).searchParams.get("select"))); };
  p.on("request", mwMit);
  await zurListe(); await oeffne(G);
  await p.waitForFunction(() => document.querySelector("#chDay path.pv-l"));
  p.off("request", mwMit);
  sql("alter table public.messwerte add column ev_w real");
  erwartet(/^400 GET \/rest\/v1\/messwerte/, "Datenbank ohne ev_w: Abfrage mit den neuen Spalten scheitert mit 400");
  ok("… dann ohne die neuen Spalten geladen", JSON.stringify(mwAbfragen) === JSON.stringify(["ts,pv_w,load_w,battery_w,soc,ev_w", "ts,pv_w,load_w"]), JSON.stringify(mwAbfragen));
  ok("… Tagesverlauf ohne Auto, ohne Batterie-Diagramm, Rest der Anlage intakt",
    (await p.locator("#chDay path.ev-l").count()) === 0 && (await p.isHidden("#lgEv")) && (await p.isHidden("#batBox")) && (await p.locator("#pNow .tile.bat").count()) === 1,
    JSON.stringify([await p.locator("#chDay path.ev-l").count(), await p.isHidden("#lgEv"), await p.isHidden("#batBox"), await p.locator("#pNow .tile.bat").count()]));
  await pruefen("Datenbank ohne ev_w");

  // Kunde sieht dasselbe wie im Pi-Dashboard; nach dem Abmelden bleibt nichts
  sql(`select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false); select public.mitglied_setzen('${gId}', 'kunde@example.ch')`);
  await abmelden();
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant"); await oeffne(G); await p.waitForSelector("#pNow .tile.bat");
  ok("Kunde: Batterie, Auto und Batterie-Diagramm seiner Anlage", (await kacheln("#pNow")).includes("Auto 0 W verbunden") && (await p.isVisible("#batBox")));
  await pruefen("Kunde mit Geräten");
  await abmelden();
  const restG = await p.evaluate(() => ({ html: document.documentElement.outerHTML, bat: document.getElementById("chBat").childNodes.length, verbr: document.getElementById("pVerbr").textContent }));
  ok("nach dem Abmelden: nichts von den Geräten im Dokument", !/Wallbox Garage|Pumpe|Batterie ca\./.test(restG.html) && restG.bat === 0 && restG.verbr === "");
  await wieFrisch("nach dem Abmelden aus einer Anlage mit Geräten");
  sql(`delete from public.anlagen where id = '${gId}'`);

  // ================================================================ Stufe 4, Teil 2: Ertrag gegen Planung (PVGIS)
  schritt = "Ertrag gegen Planung";
  const P = "PVGIS-Anlage";
  const heuteZ = sql("select to_char((now() at time zone 'Europe/Zurich')::date, 'YYYY-MM-DD')");
  const Y = Number(heuteZ.slice(0, 4)), tagHeute = Number(heuteZ.slice(8, 10)), monatHeute = Number(heuteZ.slice(5, 7));
  sql(`select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false); select public.anlage_anlegen('${P}')`);
  const pId = sql(`select id from public.anlagen where name = '${P}'`);
  sql(`select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false); select public.mitglied_setzen('${pId}', 'kunde@example.ch')`);
  // Vorjahr: Anbindung am 10. März, jeden Tag 10 kWh, im Juni nur vom 1. bis 10.; dieses Jahr jeden Tag 10 kWh bis heute
  // (heute zählt nicht). Erwartung (unten eingegeben): Mai 500 (auffällig), Dezember 1000,5 (auffällig).
  sql(`insert into public.tageswerte (anlage_id, tag, pv_wh) select '${pId}', d::date, 10000
       from generate_series(make_date(${Y - 1}, 3, 10), '${heuteZ}'::date, interval '1 day') d
       where not (d::date between make_date(${Y - 1}, 6, 11) and make_date(${Y - 1}, 6, 30))`);
  const pvZeilen = () => p.$$eval("#pvZeilen tr", (rs) => rs.map((r) => [...r.cells].map((c) => c.textContent.trim()).join("|").replace(/[’']/g, "'").replace(/[−]/g, "-")));
  const pvAnfragen = [];
  const pvMit = (r) => { if (/rpc\/pvgis_/.test(r.url())) pvAnfragen.push(`${new URL(r.url()).pathname.split("/").pop()} ${r.postData() || ""}`); };
  p.on("request", pvMit);
  const pvJahrWaehlen = async (j) => { await p.selectOption("#pvJahr", String(j)); await p.waitForFunction((jj) => document.getElementById("pvJahr").value === jj && !document.getElementById("pvVergleich").hidden && document.querySelectorAll("#pvZeilen tr").length === 13, String(j)); };

  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await oeffne(P); await p.waitForSelector("#pPvgis:not([hidden])");
  await p.waitForSelector("#pvHinweis:not([hidden])");
  ok("Solarmaa ohne Zwei-Faktor, ohne Werte: Karte mit Hinweis, ohne Formular und ohne Tabelle",
    /noch keine erwarteten Monatswerte/.test(await p.textContent("#pvHinweis")) && /Zwei-Faktor/.test(await p.textContent("#pvHinweis"))
    && (await p.isHidden("#fPvgis")) && (await p.isHidden("#pvVergleich")));
  r = await direkt("/rest/v1/rpc/pvgis_setzen", { p_anlage: pId, p_kwh: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] });
  ok("ohne Zwei-Faktor: Werte setzen direkt abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/pvgis_setzen/, "… als Fehlantwort gesehen");
  await pruefen("PVGIS ohne Zwei-Faktor");
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  await p.waitForSelector("#fPvgis:not([hidden])");
  ok("nach Zwei-Faktor: Formular mit 12 leeren Feldern, kein «Werte löschen»",
    (await p.$$eval("#fPvgis input", (is) => is.map((i) => i.value).join(""))) === "" && (await p.locator("#fPvgis input").count()) === 12 && (await p.isHidden("#pvLoeschen")));
  await pruefen("PVGIS-Formular");
  // Eingaben prüfen, bevor etwas hinausgeht
  const EIN = ["100", "200", "300", "300", "500", "300", "310", " 310 ", "300", "310,0", "300", "1'000,5"];
  for (let i = 0; i < 12; i++) await p.fill(`#pvM${i + 1}`, EIN[i]);
  pvAnfragen.length = 0;
  for (const [wert, muster] of [["abc", /^März: bitte eine Zahl in kWh eingeben/], ["1.234", /^März: «1\.234» ist mehrdeutig/], ["-5", /^März: Der Wert darf nicht negativ sein\.$/], ["−5", /^März: Der Wert darf nicht negativ sein\.$/],
    ["10000001", /^März: höchstens/], ["", /^Bitte alle 12 Monate ausfüllen \(0 ist erlaubt\)\.$/], ["  ", /^Bitte alle 12 Monate ausfüllen/]]) {
    await p.fill("#pvM3", wert); await p.tap("#pvSpeichern");
    await p.waitForFunction((m) => !document.getElementById("pvErr").hidden && new RegExp(m).test(document.getElementById("pvErr").textContent), muster.source);
    ok(`Eingabe «${wert}»: Meldung ohne Anfrage`, pvAnfragen.every((a) => !/pvgis_setzen/.test(a)), JSON.stringify(pvAnfragen));
  }
  // Rückfrage bei ungewöhnlichen Werten (unter 10 % oder über dem 10-Fachen des Durchschnitts der 12 Werte)
  await p.fill("#pvM3", "300"); await p.fill("#pvM7", "1,2");
  await p.tap("#pvSpeichern");
  await p.waitForSelector("#pvFrage:not([hidden])");
  const frage = (await p.textContent("#pvFrage")).replace(/[’']/g, "'");
  ok("ungewöhnlicher Wert: Rückfrage statt Speichern", /^Juli: 1\.2 kWh – wirklich so speichern\?/.test(frage) && (await p.textContent("#pvSpeichern")) === "Ja, so speichern"
    && pvAnfragen.every((a) => !/pvgis_setzen/.test(a)) && (await p.isHidden("#pvErr")), frage);
  await pruefen("PVGIS-Rückfrage");
  await p.fill("#pvM7", "1,3");
  ok("… Eingabe geändert: Rückfrage weg, Knopf wieder «Speichern»", (await p.isHidden("#pvFrage")) && (await p.textContent("#pvSpeichern")) === "Speichern");
  await p.tap("#pvSpeichern"); await p.waitForSelector("#pvFrage:not([hidden])");
  ok("… erneut gefragt, ohne Anfrage", pvAnfragen.every((a) => !/pvgis_setzen/.test(a)) && /^Juli: 1\.3 kWh/.test(await p.textContent("#pvFrage")));
  await p.tap("#pvSpeichern");
  await p.waitForSelector("#pvMsg:not([hidden])");
  ok("… nach der Bestätigung gespeichert", sql(`select kwh[7]::text from public.pvgis_erwartung where anlage_id = '${pId}'`) === "1.3" && (await p.isHidden("#pvFrage")) && (await p.textContent("#pvSpeichern")) === "Speichern");
  // zu gross gegenüber dem Durchschnitt, mehrere Monate in einer Frage
  for (let i = 0; i < 12; i++) await p.fill(`#pvM${i + 1}`, i === 5 ? "66000" : "1000");
  await p.tap("#pvSpeichern"); await p.waitForSelector("#pvFrage:not([hidden])");
  ok("über dem 10-Fachen des Durchschnitts: Rückfrage", /^Juni: 66.000 kWh – wirklich so speichern\? Der Wert weicht/.test(await p.textContent("#pvFrage")), await p.textContent("#pvFrage"));
  for (let i = 0; i < 12; i++) await p.fill(`#pvM${i + 1}`, i === 0 ? "0" : i === 1 ? "1" : "1000");
  await p.tap("#pvSpeichern"); await p.waitForSelector("#pvFrage:not([hidden])");
  ok("… mehrere Monate in einer Rückfrage", /^Januar: 0 kWh, Februar: 1 kWh – wirklich so speichern\? Diese Werte weichen/.test(await p.textContent("#pvFrage")), await p.textContent("#pvFrage"));
  pvAnfragen.length = 0;
  for (let i = 0; i < 12; i++) await p.fill(`#pvM${i + 1}`, EIN[i]);
  await p.tap("#pvSpeichern");
  await p.waitForSelector("#pvMsg:not([hidden])");
  ok("gewöhnliche Werte: ohne Rückfrage gespeichert, mit Dezimalkomma und Tausender-Apostroph", sql(`select kwh::text from public.pvgis_erwartung where anlage_id = '${pId}'`) === "{100,200,300,300,500,300,310,310,300,310,300,1000.5}"
    && pvAnfragen.filter((a) => /pvgis_setzen/.test(a)).length === 1);
  const pvM12 = (await p.inputValue("#pvM12")).replace(/[’']/g, "'");
  ok("… Formular zeigt die gespeicherten Werte in der Schreibweise des Portals, «Werte löschen» angeboten", pvM12 === "1'000.5" && (await p.isVisible("#pvLoeschen")) && (await p.isHidden("#pvErr")), pvM12);
  // angezeigter Wert mit drei Dezimalstellen («300.125» wäre eingetippt mehrdeutig): unverändert wieder gespeichert
  await p.fill("#pvM3", "300,125"); pvAnfragen.length = 0;
  await p.tap("#pvSpeichern"); await p.waitForFunction(() => document.getElementById("pvMsg").textContent === "Gespeichert." && !document.getElementById("pvMsg").hidden);
  ok("… angezeigt als «300.125»", (await p.inputValue("#pvM3")) === "300.125");
  await p.tap("#pvSpeichern"); await p.waitForFunction(() => document.getElementById("pvMsg").textContent === "Gespeichert." && !document.getElementById("pvMsg").hidden);
  ok("angezeigter Wert «300.125» unverändert wieder gespeichert (nicht als mehrdeutig abgelehnt)", (await p.isHidden("#pvErr")) && pvAnfragen.filter((a) => /pvgis_setzen/.test(a)).length === 2
    && sql(`select kwh[3]::text from public.pvgis_erwartung where anlage_id = '${pId}'`) === "300.125", JSON.stringify(pvAnfragen));
  await p.fill("#pvM4", "300.125");
  await p.tap("#pvSpeichern"); await p.waitForSelector("#pvErr:not([hidden])");
  ok("… in einem anderen Feld eingetippt bleibt «300.125» mehrdeutig", /^April: «300\.125» ist mehrdeutig/.test(await p.textContent("#pvErr")));
  await p.fill("#pvM4", "300");
  await p.fill("#pvM3", "300"); await p.tap("#pvSpeichern");
  await p.waitForFunction(() => document.getElementById("pvM3").value === "300" && !document.getElementById("pvMsg").hidden);
  ok("… zurück auf 100", sql(`select kwh::text from public.pvgis_erwartung where anlage_id = '${pId}'`) === "{100,200,300,300,500,300,310,310,300,310,300,1000.5}");
  ok("… Vergleich für das laufende Jahr sichtbar", (await p.isVisible("#pvVergleich")) && (await p.inputValue("#pvJahr")) === String(Y));
  ok("Jahresauswahl: vom laufenden Jahr bis zum ersten Datenjahr", JSON.stringify(await p.$$eval("#pvJahr option", (os) => os.map((o) => o.value))) === JSON.stringify([String(Y), String(Y - 1)]));
  const fixHinweis = await p.textContent("#pvVergleich");
  ok("fester Hinweis zu Ist, Abregelung und Messausfällen", fixHinweis.includes("Ist = vom Pi gemessene Produktion. Abregelung bei negativen Preisen und Messausfälle senken den Wert."));
  // laufendes Jahr: laufender Monat bis gestern, anteilig
  let zeilen = await pvZeilen();
  const lauf = zeilen[monatHeute - 1];
  ok("laufender Monat: anteilig bis gestern", tagHeute === 1 ? /^[A-ZÄ][a-zä]{2}\|[^|]+\|–\|\|$/.test(lauf) : new RegExp(`^[A-ZÄ][a-zä]{2}\\*\\|[^|]+\\|[^|]+\\|[^|]+\\|${tagHeute - 1}/${tagHeute - 1}$`).test(lauf), lauf);
  const laufKlasse = (await p.$$eval("#pvZeilen tr", (rs) => rs.map((r) => r.className)))[monatHeute - 1];
  if (tagHeute > 1 && tagHeute < 10) ok("laufender Monat vor dem 10.: nicht bewertet", laufKlasse === "frueh", laufKlasse);
  ok("Jahreszeile des laufenden Jahres: «<Jahr> bis gestern»", zeilen[12].startsWith(`${Y} bis gestern|`), zeilen[12]);
  if (monatHeute < 12) ok("künftige Monate: Erwartung, kein Ist", /^Dez\|1'001\|–\|\|$/.test(zeilen[11]), zeilen[11]);
  const htmlJahr = await p.innerHTML("#pvZeilen");
  await pruefen("PVGIS laufendes Jahr");
  // Vorjahr: vor der Anbindung, Anbindungsmonat anteilig, auffällig, Lücken, bisher
  await pvJahrWaehlen(Y - 1);
  zeilen = await pvZeilen();
  ok("Vorjahr: Monate vor der Anbindung «keine Daten», nie 0 %", zeilen[0] === "Jan|100|keine Daten" && zeilen[1] === "Feb|200|keine Daten", JSON.stringify(zeilen.slice(0, 2)));
  ok("Anbindungsmonat: anteilig ab dem ersten Tag mit Daten", zeilen[2] === "Mär*|213|220|+3 %|22/22", zeilen[2]);
  ok("Monat im Rahmen: Abweichung 0 %", zeilen[3] === "Apr|300|300|0 %|30/30", zeilen[3]);
  ok("Monat mehr als 15 % unter der Erwartung: Abweichung", zeilen[4] === "Mai|500|310|-38 %|31/31", zeilen[4]);
  ok("Monat mit Lücken: markiert, nicht bewertet", zeilen[5] === "Jun|300|100|Lücken|10/30", zeilen[5]);
  ok("Dezember mit Dezimalwert", zeilen[11] === "Dez|1'001|310|-69 %|31/31", zeilen[11]);
  // Jahr: nur bewertete Monate (ohne Juni mit Lücken): Erwartung 212,9 + 300 + 500 + 310 + 310 + 300 + 310 + 300 + 1000,5
  ok("Jahreszeile: Summe der bewerteten Monate", zeilen[12] === `${Y - 1}|3'543|2'670|-25 %|267/267`, zeilen[12]);
  ok("Zeilenklassen: auffällig, Lücken, Summe", JSON.stringify(await p.$$eval("#pvZeilen tr", (rs) => rs.map((r) => r.className))) === JSON.stringify(["", "", "", "", "auff", "luecke", "", "", "", "", "", "auff", "summe auff"]));
  ok("Hinweis «auffällig» nennt Monate und Jahr, für Solarmaa ohne «Solarmaa prüft das.»", (await p.textContent("#pvAuffaellig")).replace(/[−]/g, "-") === `Auffällig (mehr als 15 % unter der Erwartung): Mai -38 %, Dezember -69 %, ${Y - 1} -25 %.`, await p.textContent("#pvAuffaellig"));
  ok("Spaltenköpfe: «Abweichung» und «Tage mit Daten»", (await p.$eval(".pv-tab thead", (t) => t.innerText.replace(/\s+/g, " ").trim())) === "Monat Erwartet kWh Ist kWh Abweichung Tage mit Daten",
    await p.$eval(".pv-tab thead", (t) => t.innerText));
  ok("Diagramm: 10 Ist-Balken (2 auffällig, 1 mit Lücken), 12 Erwartungsstriche",
    (await p.locator("#chPvgis rect").count()) === 10 && (await p.locator("#chPvgis rect.b-auff").count()) === 2 && (await p.locator("#chPvgis rect.b-luecke").count()) === 1 && (await p.locator("#chPvgis line.erw-l").count()) === 12);
  ok("Jahreswechsel: eigene Abfrage mit p_jahr", pvAnfragen.some((a) => a.includes(`"p_jahr":${Y - 1}`)));
  await pruefen("PVGIS Vorjahr");
  await p.setViewportSize({ width: 320, height: 640 });
  await p.waitForTimeout(400);
  await pruefen("PVGIS bei 320 px Breite");
  const tabBreite = await p.$eval(".tab-wrap", (e) => [e.scrollWidth, e.clientWidth, ...[...e.querySelectorAll("tr.summe td")].map((td) => Math.round(td.getBoundingClientRect().width))]);
  ok("bei 320 px: Tabelle ohne eigenes Scrollen", tabBreite[0] <= tabBreite[1] + 1, JSON.stringify(tabBreite));
  const kopf320 = await p.$eval(".pv-tab thead", (t) => ({ text: t.innerText.replace(/\s+/g, " ").trim(),
    gequetscht: [...t.querySelectorAll("th")].filter((th) => th.scrollWidth > th.clientWidth + 1).length,
    zeilen: Math.max(...[...t.querySelectorAll("th")].map((th) => Math.round(th.getBoundingClientRect().height / parseFloat(getComputedStyle(th).lineHeight || "14")))) }));
  ok("bei 320 px: Kopf «Abw.», kein Wort abgeschnitten", kopf320.text === "Monat Erwartet kWh Ist kWh Abw. Tage mit Daten" && kopf320.gequetscht === 0, JSON.stringify(kopf320));
  await p.setViewportSize(devices["iPhone 13"].viewport);
  await p.waitForTimeout(600);
  ok("nach der Grössenänderung: Diagramm neu gezeichnet, Vorjahr bleibt", (await p.locator("#chPvgis rect").count()) === 10 && (await p.inputValue("#pvJahr")) === String(Y - 1));

  // Rechnung mit festem «heute» (Antwort der Datenbank nachgebildet): anteilige Erwartung, Grenze, Tag < 10, Testerbeispiel
  const tageIm = (j, m) => new Date(j, m, 0).getDate();
  const nachbild = (jahr, heute, monate) => ({ jahr, heute, erste_daten: `${Y - 2}-01-01`, erwartung: true, geaendert: null,
    monate: monate.map((x, i) => ({ monat: i + 1, erwartet_kwh: 1000, tage_gesamt: tageIm(jahr, i + 1), ...x })) });
  const voll = (jahr, m, ist) => ({ ist_kwh: ist, tage_mit_daten: tageIm(jahr, m), tage_im_monat: tageIm(jahr, m), tage_seit_anbindung: tageIm(jahr, m) });
  const offen = { ist_kwh: null, tage_mit_daten: 0, tage_im_monat: 0, tage_seit_anbindung: 0 };
  const nachgebildet = async (d, wahl) => {
    const h = (route) => route.fulfill({ status: 200, contentType: "application/json", body: JSON.stringify(d) });
    await p.route("**/rest/v1/rpc/pvgis_vergleich", h);
    await p.selectOption("#pvJahr", String(wahl));
    await p.waitForFunction((t) => document.querySelector("#pvZeilen tr.summe td")?.textContent === t, d.jahr === Y ? `${d.jahr} bis gestern` : String(d.jahr));
    await p.unroute("**/rest/v1/rpc/pvgis_vergleich", h);
    return { zeilen: await pvZeilen(), klassen: await p.$$eval("#pvZeilen tr", (rs) => rs.map((r) => r.className)), auff: (await p.isHidden("#pvAuffaellig")) ? "" : (await p.textContent("#pvAuffaellig")).replace(/[−]/g, "-") };
  };
  // Testerbeispiel: alle Monate 99 % der Erwartung, Juli ohne Daten -> Jahr -1 %, nicht auffällig
  const vj = Y - 1, tageVj = Array.from({ length: 12 }, (_, i) => tageIm(vj, i + 1)).reduce((a, t) => a + t, 0) - 31;
  let nb = await nachbild(vj, `${Y}-01-20`, Array.from({ length: 12 }, (_, i) => (i === 6 ? { ist_kwh: null, tage_mit_daten: 0, tage_im_monat: 31, tage_seit_anbindung: 31 } : voll(vj, i + 1, 990))));
  nb = await nachgebildet(nb, Y);
  ok("Testerbeispiel: Juli ohne Daten «Lücken», Jahr -1 %, nichts auffällig", nb.zeilen[6] === "Jul|1'000|–|Lücken|0/31" && nb.zeilen[0] === "Jan|1'000|990|-1 %|31/31"
    && nb.zeilen[12] === `${vj}|11'000|10'890|-1 %|${tageVj}/${tageVj}` && nb.auff === "" && !nb.klassen.some((k) => /auff/.test(k)), JSON.stringify(nb));
  // laufendes Jahr, heute der 5. Mai: Grenze, Lücken, anteilig, laufender Monat nicht bewertet
  const lauf5 = (tag, istMai) => nachbild(Y, `${Y}-05-${String(tag).padStart(2, "0")}`, [voll(Y, 1, 846), voll(Y, 2, 845),
    { ist_kwh: 800, tage_mit_daten: 27, tage_im_monat: 31, tage_seit_anbindung: 31 }, { ist_kwh: 840, tage_mit_daten: 28, tage_im_monat: 30, tage_seit_anbindung: 30 },
    { ist_kwh: istMai, tage_mit_daten: tag - 1, tage_im_monat: tag - 1, tage_seit_anbindung: tag - 1 }, offen, offen, offen, offen, offen, offen, offen]);
  nb = await nachgebildet(await lauf5(5, 50), Y);
  const feb = tageIm(Y, 2);
  ok("Grenze: -15,4 % ergibt «-15 %», nicht auffällig", nb.zeilen[0] === "Jan|1'000|846|-15 %|31/31" && nb.klassen[0] === "", JSON.stringify([nb.zeilen[0], nb.klassen[0]]));
  ok("Grenze: -15,5 % ergibt «-16 %», auffällig", nb.zeilen[1] === `Feb|1'000|845|-16 %|${feb}/${feb}` && nb.klassen[1] === "auff", JSON.stringify([nb.zeilen[1], nb.klassen[1]]));
  ok("Daten an 27 von 31 Tagen (87 %): «Lücken», Erwartung für den ganzen Zeitraum", nb.zeilen[2] === "Mär|1'000|800|Lücken|27/31" && nb.klassen[2] === "luecke", nb.zeilen[2]);
  ok("Daten an 28 von 30 Tagen: verglichen mit 28/30 der Erwartung, mit Stern", nb.zeilen[3] === "Apr*|933|840|-10 %|28/30" && nb.klassen[3] === "", nb.zeilen[3]);
  ok("laufender Monat am 5.: Abweichung angezeigt, nicht auffällig", nb.zeilen[4] === "Mai*|129|50.0|-61 %|4/4" && nb.klassen[4] === "frueh", JSON.stringify([nb.zeilen[4], nb.klassen[4]]));
  ok("… Jahreszeile ohne den laufenden Monat und ohne Lücken: Jan, Feb, Apr", nb.zeilen[12] === `${Y} bis gestern|2'933|2'531|-14 %|${31 + feb + 28}/${31 + feb + 30}` && nb.klassen[12] === "summe", nb.zeilen[12]);
  ok("… Hinweis nennt nur Februar", nb.auff === "Auffällig (mehr als 15 % unter der Erwartung): Februar -16 %.", nb.auff);
  nb = await nachgebildet(await lauf5(10, 100), Y - 1);
  ok("laufender Monat am 10.: bewertet und auffällig", nb.zeilen[4] === "Mai*|290|100|-66 %|9/9" && nb.klassen[4] === "auff", JSON.stringify([nb.zeilen[4], nb.klassen[4]]));
  ok("… Jahreszeile mit dem laufenden Monat, auffällig", nb.zeilen[12] === `${Y} bis gestern|3'224|2'631|-18 %|${31 + feb + 28 + 9}/${31 + feb + 30 + 9}` && nb.klassen[12] === "summe auff"
    && nb.auff === `Auffällig (mehr als 15 % unter der Erwartung): Februar -16 %, Mai -66 %, ${Y} bis gestern -18 %.`, JSON.stringify([nb.zeilen[12], nb.auff]));
  nb = await nachgebildet(nachbild(Y, `${Y}-01-05`, [{ ist_kwh: 10, tage_mit_daten: 4, tage_im_monat: 4, tage_seit_anbindung: 4 }, ...Array(11).fill(offen)]), Y - 1);
  ok("am 5. Januar: Januar nicht bewertet, Jahreszeile «keine Bewertung»", nb.zeilen[0] === "Jan*|129|10.0|-92 %|4/4" && nb.klassen[0] === "frueh" && nb.zeilen[12] === `${Y} bis gestern|–|keine Bewertung` && nb.auff === "", JSON.stringify(nb));
  // Monat der Anbindung (Oktober des Vorjahres): mit 1 und 4 Tagen nicht bewertet, mit 9 Tagen bewertet; Ist jeweils 40 % der anteiligen Erwartung
  const anb = (n) => nachbild(vj, `${Y}-01-20`, Array.from({ length: 12 }, (_, i) => (i < 9 ? { ist_kwh: null, tage_mit_daten: 0, tage_im_monat: tageIm(vj, i + 1), tage_seit_anbindung: 0 }
    : i === 9 ? { ist_kwh: Math.round((400 * n) / 31 * 1000) / 1000, tage_mit_daten: n, tage_im_monat: 31, tage_seit_anbindung: n } : voll(vj, i + 1, 990))));
  let wahlAnb = Y - 1;                                // jedes Mal ein anderes Jahr als das angezeigte wählen
  for (const n of [1, 4, 9]) {
    nb = await nachgebildet(await anb(n), wahlAnb); wahlAnb = Y;
    if (n < 9) {
      const okt = { 1: "Okt*|32.3|12.9|-60 %|1/1", 4: "Okt*|129|51.6|-60 %|4/4" }[n];
      ok(`Anbindungsmonat mit ${n} Tag(en): Abweichung grau, nicht auffällig, nicht in der Jahreszeile`, nb.zeilen[9] === okt
        && nb.klassen[9] === "frueh" && nb.zeilen[12] === `${vj}|2'000|1'980|-1 %|61/61` && nb.auff === "", JSON.stringify(nb));
    } else {
      ok("Anbindungsmonat mit 9 Tagen: bewertet, auffällig, in der Jahreszeile", nb.zeilen[9] === "Okt*|290|116|-60 %|9/9" && nb.klassen[9] === "auff"
        && nb.zeilen[12] === `${vj}|2'290|2'096|-8 %|70/70` && nb.auff === "Auffällig (mehr als 15 % unter der Erwartung): Oktober -60 %.", JSON.stringify(nb));
    }
  }
  await pruefen("PVGIS nachgebildet");
  await pvJahrWaehlen(Y); await pvJahrWaehlen(Y - 1);

  // Wettläufe: Jahr gewechselt, bevor die Antwort fürs Vorjahr da ist
  const langsamJahr = async (route) => { if ((route.request().postData() || "").includes(`"p_jahr":${Y - 1}`)) await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); };
  await pvJahrWaehlen(Y);
  await p.route("**/rest/v1/rpc/pvgis_vergleich", langsamJahr);
  await p.selectOption("#pvJahr", String(Y - 1));
  ok("während das Vorjahr lädt: keine Zeilen des vorherigen Jahres", (await p.locator("#pvZeilen tr").count()) === 0);
  await pvJahrWaehlen(Y);
  await p.waitForTimeout(3000);                      // die verspätete Antwort fürs Vorjahr ist jetzt da
  await p.unroute("**/rest/v1/rpc/pvgis_vergleich", langsamJahr);
  ok("verspätete Antwort fürs Vorjahr überschreibt das gewählte Jahr nicht", (await p.inputValue("#pvJahr")) === String(Y) && (await p.innerHTML("#pvZeilen")) === htmlJahr);
  // Wettläufe: Vergleich von P kommt erst, wenn Anlage A angezeigt wird (A hat keine Werte)
  const langsamP = async (route) => { if ((route.request().postData() || "").includes(pId)) await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); };
  await p.route("**/rest/v1/rpc/pvgis_vergleich", langsamP);
  await zurListe(); await oeffne(P); await zurListe(); await oeffne(A);
  await p.waitForSelector("#pvHinweis:not([hidden])");
  await p.waitForTimeout(3000);
  await p.unroute("**/rest/v1/rpc/pvgis_vergleich", langsamP);
  ok("verspäteter Vergleich von P erscheint nicht bei A", (await p.textContent("#pName")) === A && (await p.isHidden("#pvVergleich")) && (await p.locator("#pvZeilen tr").count()) === 0
    && (await p.inputValue("#pvM12")) === "" && (await p.isHidden("#pvLoeschen")));
  // Speichern bei A mit den Feldern, die nach dem Wechsel leer sind: nichts geht an P
  pvAnfragen.length = 0;
  await p.tap("#pvSpeichern");
  await p.waitForSelector("#pvErr:not([hidden])");
  ok("bei A: leeres Formular wird nicht gesendet, nichts an P", !pvAnfragen.some((a) => /pvgis_setzen/.test(a)) && sql(`select count(*) from public.pvgis_erwartung where anlage_id = '${aId}'`) === "0");
  // Abmelden, während der Vergleich lädt
  await zurListe();
  await p.route("**/rest/v1/rpc/pvgis_vergleich", langsamP);
  await oeffne(P);
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(3000);
  await p.unroute("**/rest/v1/rpc/pvgis_vergleich", langsamP);
  const pvRest = await p.evaluate(() => ({ zeilen: document.getElementById("pvZeilen").textContent, karte: document.getElementById("pPvgis").hidden, diagramm: document.getElementById("chPvgis").childNodes.length,
    felder: [...document.querySelectorAll("#fPvgis input")].map((i) => i.value).join(""), jahre: document.getElementById("pvJahr").options.length }));
  ok("Abmelden während der Vergleich lädt: nichts davon im Dokument", pvRest.zeilen === "" && pvRest.karte && pvRest.diagramm === 0 && pvRest.felder === "" && pvRest.jahre === 0, JSON.stringify(pvRest));
  await wieFrisch("nach dem Abmelden aus dem PVGIS-Vergleich");
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));

  // Kunde: sieht den Vergleich seiner Anlage, kein Formular; ohne Werte keine Karte
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant");
  await oeffne(P); await p.waitForSelector("#pvVergleich:not([hidden])");
  ok("Kunde: Vergleich ohne Formular, ohne «Werte löschen», ohne Hinweis", (await p.isHidden("#fPvgis")) && (await p.isHidden("#pvLoeschen")) && (await p.isHidden("#pvHinweis")));
  await pvJahrWaehlen(Y - 1);
  ok("Kunde: dieselbe Bewertung wie Solarmaa", (await pvZeilen())[12] === `${Y - 1}|3'543|2'670|-25 %|267/267`);
  ok("Kunde: bei «auffällig» der Satz «Solarmaa prüft das.»", (await p.textContent("#pvAuffaellig")).replace(/[−]/g, "-").endsWith(`${Y - 1} -25 %. Solarmaa prüft das.`), await p.textContent("#pvAuffaellig"));
  // Grössenänderung: das Diagramm wird mit der neuen Breite neu gezeichnet (auch neben der Karte «Nachrichten»)
  const pvViewBox = () => p.$eval("#chPvgis", (s) => s.getAttribute("viewBox"));
  const vbVorher = await pvViewBox();
  await p.setViewportSize({ width: 700, height: 844 });
  await p.waitForFunction((v) => document.getElementById("chPvgis").getAttribute("viewBox") !== v, vbVorher, { timeout: 5000 }).catch(() => {});
  const vbNachher = await pvViewBox();
  await p.setViewportSize(devices["iPhone 13"].viewport);
  ok("PVGIS-Diagramm nach Änderung der Fenstergrösse neu gezeichnet (breiter)", Number(vbNachher.split(" ")[2]) > Number(vbVorher.split(" ")[2]), `${vbVorher} -> ${vbNachher}`);
  await p.waitForFunction((v) => document.getElementById("chPvgis").getAttribute("viewBox") === v, vbVorher, { timeout: 5000 });
  r = await direkt("/rest/v1/rpc/pvgis_setzen", { p_anlage: pId, p_kwh: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] });
  ok("Kunde: Werte setzen abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/pvgis_setzen/, "… als Fehlantwort gesehen");
  await pruefen("Kunde mit PVGIS-Vergleich");
  await zurListe(); await oeffne(A); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Kunde: Anlage ohne Werte zeigt keine Karte", await p.isHidden("#pPvgis"));
  // Rückfall: Datenbank ohne die Funktion (404) -> Karte weg, Rest der Anlage intakt
  await p.route("**/rest/v1/rpc/pvgis_vergleich", (route) => route.fulfill({ status: 404, contentType: "application/json", body: '{"code":"PGRST202","message":"Could not find the function public.pvgis_vergleich"}' }));
  await zurListe(); await oeffne(P); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Rückfall (Kunde): ohne Funktion keine Karte, Anlage sonst intakt", (await p.isHidden("#pPvgis")) && (await p.locator("#pToday .tile").count()) > 0);
  erwartet(/^404 POST \/rest\/v1\/rpc\/pvgis_vergleich/, "… die Abfrage lieferte wirklich 404");
  await abmelden();
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant"); await oeffne(P); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Rückfall (Solarmaa): ohne Funktion keine Karte, kein Fehler", (await p.isHidden("#pPvgis")) && (await p.isHidden("#pvErr")));
  erwartet(/^404 POST \/rest\/v1\/rpc\/pvgis_vergleich/, "… auch hier 404");
  await p.unroute("**/rest/v1/rpc/pvgis_vergleich");
  // Werte löschen: erst beim zweiten Tippen
  await zurListe(); await oeffne(P); await p.waitForSelector("#fMfa:not([hidden])");
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  await p.waitForSelector("#pvLoeschen:not([hidden])");
  await p.tap("#pvLoeschen"); await p.waitForTimeout(500);
  ok("Werte löschen: einmal tippen fragt nur nach", /Wirklich/.test(await p.textContent("#pvLoeschen")) && sql(`select count(*) from public.pvgis_erwartung where anlage_id = '${pId}'`) === "1");
  await p.tap("#pvLoeschen");
  await p.waitForSelector("#pvLoeschen", { state: "hidden" });
  ok("zweites Tippen löscht: Tabelle weg, Hinweis, Felder leer", sql(`select count(*) from public.pvgis_erwartung where anlage_id = '${pId}'`) === "0"
    && (await p.isHidden("#pvVergleich")) && /noch keine erwarteten Monatswerte/.test(await p.textContent("#pvHinweis")) && (await p.inputValue("#pvM1")) === ""
    && /gelöscht/.test(await p.textContent("#pvMsg")));
  await pruefen("PVGIS gelöscht");
  await abmelden();
  await wieFrisch("nach dem Abmelden aus der Anlage mit PVGIS-Formular");
  p.off("request", pvMit);
  sql(`delete from public.anlagen where id = '${pId}'`);

  // ================================================================ Stufe 4, Teil 3: Wartung
  schritt = "Wartung";
  const W = "Wartungs-Anlage", W2 = "Wartung Zweitanlage";
  const alsChef = `select set_config('request.jwt.claims', '{"sub":"${CHEF}","aal":"aal2"}', false);`;
  sql(`${alsChef} select public.anlage_anlegen('${W}'); select public.anlage_anlegen('${W2}')`);
  const wId = sql(`select id from public.anlagen where name = '${W}'`), w2Id = sql(`select id from public.anlagen where name = '${W2}'`);
  sql(`${alsChef} select public.mitglied_setzen('${wId}', 'kunde@example.ch'); select public.mitglied_setzen('${w2Id}', 'kunde@example.ch')`);
  sql(`insert into public.wartung_arbeiten (anlage_id, name, intervall_monate, letztes_datum) values ('${w2Id}', 'Wechselrichter prüfen', 12, '2024-01-15')`);
  sql(`insert into public.wartung_arbeiten (anlage_id, name, intervall_monate, sichtbar_kunde) values ('${w2Id}', 'Blitzschutz', 60, false)`);
  const heuteW = sql("select to_char((now() at time zone 'Europe/Zurich')::date, 'YYYY-MM-DD')");
  const morgenW = sql("select to_char((now() at time zone 'Europe/Zurich')::date + 1, 'YYYY-MM-DD')");
  const tagW = (iso) => `${iso.slice(8, 10)}.${iso.slice(5, 7)}.${iso.slice(0, 4)}`;
  // Erwartung aus der Datenbank (Hilfsfunktionen der Wartung, als Eigentümer): «fällig am|Status»
  const erwW = (letztes, monate) => sql(`select to_char(public.wartung_faellig_am('${letztes}', ${monate}), 'DD.MM.YYYY') || '|' || public.wartung_status(public.wartung_faellig_am('${letztes}', ${monate}), (now() at time zone 'Europe/Zurich')::date, 30)`).split("|");
  const PILLE_W = { ok: "ok", bald: "bald fällig", ueberfaellig: "überfällig", ohne_datum: "ohne Datum" };
  const wtAnfragen = [];
  const wtMit = (rq) => { if (/rpc\/wartung_/.test(rq.url())) wtAnfragen.push(`${new URL(rq.url()).pathname.split("/").pop()} ${rq.postData() || ""}`); };
  p.on("request", wtMit);
  const zeileW = (name) => p.locator("#wtListe li", { hasText: name });
  // Name, Pillen und Angaben einer Zeile, mit Leerzeichen getrennt (ohne Knöpfe)
  const zeileText = async (name) => zeileW(name).evaluate((li) => [...li.querySelectorAll(".wt > b, .wt > .pill, .wt > .muted")].map((e) => e.textContent.trim()).join(" "));
  const listePille = async (name) => (await p.locator(`.plant:has-text("${name}") .p-wt .pill`).allTextContents()).map((t) => t.trim()).join(" | ");
  const wtFehlerText = async (muster) => { await p.waitForFunction((m) => !document.getElementById("wtErr").hidden && new RegExp(m).test(document.getElementById("wtErr").textContent), muster.source); };

  // Liste: Solarmaa sieht fällige Wartungen pro Anlage und oben zusammengezählt (ohne Zwei-Faktor)
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant");
  await p.waitForFunction((n) => (document.querySelector(`.plant[data-id="${n}"] .p-wt`)?.textContent || "").includes("überfällig"), w2Id);
  ok("Liste: Zweitanlage mit «1 Wartung überfällig» (rot) und «1 ohne Datum» (grau), Wartungs-Anlage ohne Pille",
    (await listePille(W2)) === "1 Wartung überfällig | 1 ohne Datum" && (await p.getAttribute(`.plant[data-id="${w2Id}"] .p-wt .pill`, "class")).includes("bad")
    && (await p.getAttribute(`.plant[data-id="${w2Id}"] .p-wt .pill:nth-child(2)`, "class")).includes("off") && (await listePille(W)) === "", await listePille(W2));
  ok("Liste: Zusammenfassung oben", (await p.textContent("#summary")).includes("1 Wartung überfällig1 ohne Datum"), await p.textContent("#summary"));
  await pruefen("Liste mit fälliger Wartung");

  // Anlage ohne Arbeiten, ohne Zwei-Faktor: Karte mit Hinweis, ohne Knöpfe
  await oeffne(W); await p.waitForSelector("#pWartung:not([hidden])"); await p.waitForSelector("#wtHinweis:not([hidden])");
  ok("Solarmaa ohne Zwei-Faktor: Karte, «Noch keine Wartungsarbeiten», Hinweis, kein «Neue Arbeit»",
    /Noch keine Wartungsarbeiten/.test(await p.textContent("#wtListe")) && /Zwei-Faktor/.test(await p.textContent("#wtHinweis")) && (await p.isHidden("#wtNeu")));
  r = await direkt("/rest/v1/rpc/wartung_setzen", { p_id: null, p_anlage: wId, p_name: "Direkt", p_intervall: 12, p_letztes: null, p_sichtbar: true });
  ok("ohne Zwei-Faktor: Arbeit anlegen direkt abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/wartung_setzen/, "… als Fehlantwort gesehen");
  await pruefen("Wartung ohne Zwei-Faktor");
  await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]"); await p.waitForSelector("#mfaOk:not([hidden])");
  await p.waitForSelector("#wtNeu:not([hidden])");
  ok("nach Zwei-Faktor: «Neue Arbeit», kein Hinweis", await p.isHidden("#wtHinweis"));

  // Neue Arbeit: Vorschlag, Eingaben prüfen, anlegen ohne Datum
  await p.tap("#wtNeu"); await p.waitForSelector("#fWt:not([hidden])");
  ok("Formular «Neue Arbeit»: Vorschläge, kein «Löschen», sichtbar für Kunde vorgewählt",
    (await p.isVisible("#wtVorschlaege")) && (await p.isHidden("#wtLoeschen")) && (await p.inputValue("#wtSichtbar")) === "true" && (await p.inputValue("#wtName")) === "");
  await p.tap('#wtVorschlaege button[data-name="Reinigung"]');
  ok("Vorschlag füllt den Namen", (await p.inputValue("#wtName")) === "Reinigung");
  await pruefen("Formular Neue Arbeit");
  wtAnfragen.length = 0;
  for (const [iv, letztes, muster] of [["0", "", /^Intervall: bitte eine ganze Zahl von 1 bis 120/], ["121", "", /^Intervall/], ["abc", "", /^Intervall/], ["", "", /^Intervall/],
    ["12", morgenW, /^Das Datum darf nicht in der Zukunft/]]) {
    await p.fill("#wtIntervall", iv); await p.fill("#wtLetztes", letztes); await p.tap("#wtSpeichern");
    await wtFehlerText(muster);
    ok(`Eingabe Intervall «${iv}», Datum «${letztes}»: Meldung ohne Anfrage`, !wtAnfragen.some((a) => /wartung_setzen/.test(a)), JSON.stringify(wtAnfragen));
  }
  await p.fill("#wtName", "  "); await p.fill("#wtIntervall", "12"); await p.fill("#wtLetztes", ""); await p.tap("#wtSpeichern");
  await wtFehlerText(/^Bitte einen Namen/);
  ok("leerer Name: Meldung ohne Anfrage", !wtAnfragen.some((a) => /wartung_setzen/.test(a)));
  await p.fill("#wtName", "Reinigung"); await p.tap("#wtSpeichern");
  await p.waitForSelector("#fWt", { state: "hidden" }); await p.waitForFunction(() => /Reinigung/.test(document.getElementById("wtListe").textContent));
  ok("angelegt: «ohne Datum», Meldung, Formular zu", (await zeileText("Reinigung")).startsWith("Reinigung ohne Datum noch nie erledigt oder Datum unbekannt · alle 12 Monate")
    && (await p.textContent("#wtMsg")) === "«Reinigung» erfasst." && (await p.isHidden("#wtErr")), await zeileText("Reinigung"));
  ok("in der Datenbank: Reinigung, 12 Monate, ohne Datum, sichtbar", sql(`select name || '/' || intervall_monate || '/' || coalesce(letztes_datum::text, 'null') || '/' || sichtbar_kunde from public.wartung_arbeiten where anlage_id = '${wId}'`) === "Reinigung/12/null/true");

  // zweite Arbeit: Monatsende, nur Solarmaa
  await p.tap("#wtNeu"); await p.tap('#wtVorschlaege button[data-name="Anlagecheck"]');
  await p.fill("#wtIntervall", "1"); await p.fill("#wtLetztes", "2025-01-31"); await p.selectOption("#wtSichtbar", "false");
  await p.tap("#wtSpeichern"); await p.waitForFunction(() => /Anlagecheck/.test(document.getElementById("wtListe").textContent));
  ok("Monatsende: 31.01. + 1 Monat = fällig am 28.02., überfällig, «nur Solarmaa»",
    (await zeileText("Anlagecheck")).startsWith("Anlagecheck überfällig nur Solarmaa zuletzt 31.01.2025 · jeden Monat · fällig am 28.02.2025"), await zeileText("Anlagecheck"));
  ok("Reihenfolge: ohne Datum zuerst", (await p.$$eval("#wtListe li b", (bs) => bs.map((b) => b.textContent))).join(",") === "Reinigung,Anlagecheck");
  await pruefen("Wartung mit zwei Arbeiten");

  // Erledigt: zweistufig, Datum vorbelegt heute, Bemerkung als Text
  await zeileW("Reinigung").locator('button[data-aktion="erledigt"]').tap();
  await p.waitForSelector("#fWtErledigt:not([hidden])");
  ok("Erledigt: Datum vorbelegt mit heute, Titel mit Name", (await p.inputValue("#wtDatum")) === heuteW && (await p.textContent("#wtErledigtTitel")) === "«Reinigung» erledigt");
  wtAnfragen.length = 0;
  await p.tap("#wtErledigtOk"); await p.waitForTimeout(300);
  ok("Erledigt: einmal tippen fragt nur nach", (await p.textContent("#wtErledigtOk")) === `Wirklich eintragen: erledigt am ${tagW(heuteW)}?` && !wtAnfragen.some((a) => /wartung_erledigt/.test(a)));
  await p.fill("#wtBemerkung", '<img src=x onerror="window.xss = 1">Module gereinigt');
  ok("Erledigt: Eingabe nimmt die Rückfrage zurück", (await p.textContent("#wtErledigtOk")) === "Erledigt eintragen");
  await p.fill("#wtDatum", morgenW); await zweimal("#wtErledigtOk");
  await wtFehlerText(/^Das Datum darf nicht in der Zukunft/);
  ok("Erledigt: Datum morgen wird ohne Anfrage abgelehnt", !wtAnfragen.some((a) => /wartung_erledigt/.test(a)) && (await p.textContent("#wtErledigtOk")) === "Erledigt eintragen");
  await p.fill("#wtDatum", heuteW);
  await zweimal("#wtErledigtOk");
  await p.waitForSelector("#fWtErledigt", { state: "hidden" });
  await p.waitForFunction(() => /zuletzt/.test(document.querySelector("#wtListe li:last-child")?.textContent || "") && !/ohne Datum/.test(document.getElementById("wtListe").textContent));
  const [faelligR] = erwW(heuteW, 12);
  ok("Pille wechselt: Reinigung jetzt «ok», fällig in 12 Monaten", (await zeileText("Reinigung")).startsWith(`Reinigung ok zuletzt ${tagW(heuteW)} · alle 12 Monate · fällig am ${faelligR}`), await zeileText("Reinigung"));
  ok("Meldung nach Erledigt", (await p.textContent("#wtMsg")) === `«Reinigung» als erledigt eingetragen (${tagW(heuteW)}).`);
  await p.waitForFunction(() => { const r = document.getElementById("wtMsg").getBoundingClientRect(); return r.height > 0 && r.top >= 0 && r.bottom <= window.innerHeight; });
  ok("Meldung nach Erledigt steht im Sichtbereich", true);
  ok("in der Datenbank: Verlauf mit Bemerkung und Person", sql(`select count(*) || '/' || min(erledigt_von) from public.wartung_verlauf where anlage_id = '${wId}'`) === "1/chef@solarmaa.ch");

  // Älteres Datum nachtragen: steht im Verlauf, Fälligkeit bleibt
  await zeileW("Reinigung").locator('button[data-aktion="erledigt"]').tap();
  await p.fill("#wtDatum", "2024-05-02"); await zweimal("#wtErledigtOk");
  await p.waitForSelector("#fWtErledigt", { state: "hidden" });
  await p.waitForFunction(() => /02\.05\.2024/.test(document.getElementById("wtMsg").textContent));
  ok("älteres Datum nachgetragen: letztes Datum bleibt heute", (await zeileText("Reinigung")).includes(`zuletzt ${tagW(heuteW)}`));
  // Verlauf aufklappen und wieder zu
  await zeileW("Reinigung").locator('button[data-aktion="verlauf"]').tap();
  await p.waitForFunction(() => document.querySelectorAll("#wtVerlaufListe li b").length === 2);
  ok("Verlauf: neueste zuerst, Bemerkung als Text", (await p.$$eval("#wtVerlaufListe li b", (bs) => bs.map((b) => b.textContent))).join(",") === `${tagW(heuteW)},02.05.2024`
    && (await p.textContent("#wtVerlaufListe")).includes('<img src=x onerror="window.xss = 1">Module gereinigt') && (await p.locator("#wtVerlaufListe img").count()) === 0
    && (await p.evaluate(() => window.xss)) === undefined && (await p.textContent("#wtVerlaufTitel")) === "Verlauf «Reinigung»");
  await pruefen("Wartung Verlauf");
  await zeileW("Reinigung").locator('button[data-aktion="verlauf"]').tap();
  ok("Verlauf: zweites Tippen klappt zu", await p.isHidden("#wtVerlauf"));

  // Bearbeiten und Löschen (zweistufig)
  await p.tap("#wtNeu"); await p.fill("#wtName", "Probe löschen"); await p.fill("#wtIntervall", "120"); await p.tap("#wtSpeichern");
  await p.waitForFunction(() => /Probe löschen/.test(document.getElementById("wtListe").textContent));
  await zeileW("Anlagecheck").locator('button[data-aktion="bearbeiten"]').tap();
  await p.waitForSelector("#fWt:not([hidden])");
  ok("Bearbeiten: Felder gefüllt, «Löschen» da, keine Vorschläge", (await p.inputValue("#wtName")) === "Anlagecheck" && (await p.inputValue("#wtIntervall")) === "1"
    && (await p.inputValue("#wtLetztes")) === "2025-01-31" && (await p.inputValue("#wtSichtbar")) === "false" && (await p.isVisible("#wtLoeschen")) && (await p.isHidden("#wtVorschlaege"))
    && (await p.textContent("#wtFormTitel")) === "Arbeit bearbeiten");
  await p.fill("#wtIntervall", "24"); await p.tap("#wtSpeichern");
  await p.waitForFunction(() => /alle 24 Monate/.test(document.getElementById("wtListe").textContent));
  const [faelligA, stA] = erwW("2025-01-31", 24);
  ok("Bearbeiten: Intervall übernommen, Fälligkeit neu gerechnet", (await zeileText("Anlagecheck")).startsWith(`Anlagecheck ${PILLE_W[stA]} nur Solarmaa zuletzt 31.01.2025 · alle 24 Monate · fällig am ${faelligA}`), await zeileText("Anlagecheck"));
  await zeileW("Probe löschen").locator('button[data-aktion="bearbeiten"]').tap();
  await p.tap("#wtLoeschen"); await p.waitForTimeout(300);
  ok("Löschen: einmal tippen fragt nur nach", (await p.textContent("#wtLoeschen")) === "Wirklich löschen (samt Verlauf)?" && sql(`select count(*) from public.wartung_arbeiten where name = 'Probe löschen'`) === "1");
  await p.tap("#wtLoeschen");
  await p.waitForFunction(() => !/Probe löschen/.test(document.getElementById("wtListe").textContent));
  ok("zweites Tippen löscht", sql(`select count(*) from public.wartung_arbeiten where name = 'Probe löschen'`) === "0" && (await p.textContent("#wtMsg")) === "«Probe löschen» gelöscht.");
  await p.setViewportSize({ width: 320, height: 640 });
  await zeileW("Reinigung").locator('button[data-aktion="erledigt"]').tap();
  await pruefen("Wartung auf 320 px mit offenem Formular");
  await p.setViewportSize(devices["iPhone 13"].viewport);
  await p.tap("#wtErledigtZu");

  // Liste zählt neu: Anlagecheck ist bei 24 Monaten je nach Datum ok/bald/überfällig, Zweitanlage überfällig
  await zurListe();
  const nW = stA === "ok" ? 0 : 1;
  await p.waitForFunction(() => document.querySelectorAll(".plant").length > 0);
  ok("Liste zählt nach Erledigt und Bearbeiten neu", (await listePille(W)) === (nW ? (stA === "ueberfaellig" ? "1 Wartung überfällig" : "1 Wartung fällig") : "") && (await listePille(W2)) === "1 Wartung überfällig | 1 ohne Datum",
    JSON.stringify([await listePille(W), stA]));
  await abmelden();

  // Kunde: nur lesen, nur sichtbare Arbeiten, pro Anlage nur deren Arbeiten; keine Pillen in der Liste
  wtAnfragen.length = 0;
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant");
  await p.waitForTimeout(500);
  ok("Kunde: keine Wartungspillen in der Liste, keine Abfrage wartung_faellig", (await p.locator(".p-wt").count()) === 0 && !/Wartung/.test(await p.textContent("#summary"))
    && !wtAnfragen.some((a) => /wartung_faellig/.test(a)));
  await oeffne(W); await p.waitForSelector("#pWartung:not([hidden]) #wtListe li");
  ok("Kunde: nur «Reinigung» (nicht «nur Solarmaa»), ohne Knöpfe, ohne «Neue Arbeit», ohne Hinweis",
    (await p.$$eval("#wtListe li b", (bs) => bs.map((b) => b.textContent))).join(",") === "Reinigung" && (await p.locator("#wtListe button").count()) === 0
    && (await p.isHidden("#wtNeu")) && (await p.isHidden("#wtHinweis")) && (await zeileText("Reinigung")).startsWith(`Reinigung ok zuletzt ${tagW(heuteW)}`));
  ok("Kunde: keine Bemerkung im Dokument", !(await p.content()).includes("Module gereinigt"));
  const idR = sql(`select id from public.wartung_arbeiten where anlage_id = '${wId}' and name = 'Reinigung'`);
  r = await direkt("/rest/v1/rpc/wartung_verlauf", { p_arbeit: idR });
  ok("Kunde: Verlauf direkt abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/wartung_verlauf/, "… als Fehlantwort gesehen");
  r = await direkt("/rest/v1/rpc/wartung_erledigt", { p_id: idR });
  ok("Kunde: Erledigt direkt abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/wartung_erledigt/, "… als Fehlantwort gesehen");
  await pruefen("Kunde mit Wartung");
  await zurListe(); await oeffne(W2); await p.waitForFunction(() => /Wechselrichter prüfen/.test(document.getElementById("wtListe").textContent));
  ok("Kunde, zweite Anlage: nur deren Arbeit", (await p.$$eval("#wtListe li b", (bs) => bs.map((b) => b.textContent))).join(",") === "Wechselrichter prüfen"
    && (await zeileText("Wechselrichter prüfen")).startsWith("Wechselrichter prüfen überfällig zuletzt 15.01.2024 · alle 12 Monate · fällig am 15.01.2025")
    && (await p.textContent("#wtHinweis")) === "Solarmaa plant diese Arbeiten und meldet sich für einen Termin." && (await p.isVisible("#wtHinweis")));
  await zurListe(); await oeffne(A); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Kunde: Anlage ohne Arbeiten zeigt keine Karte", await p.isHidden("#pWartung"));
  // Rückfall: Datenbank ohne Wartung (404)
  await p.route("**/rest/v1/rpc/wartung_liste", (route) => route.fulfill({ status: 404, contentType: "application/json", body: '{"code":"PGRST202","message":"Could not find the function public.wartung_liste"}' }));
  await zurListe(); await oeffne(W); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Rückfall (Kunde): ohne Funktion keine Karte, Anlage sonst intakt", (await p.isHidden("#pWartung")) && (await p.locator("#pToday .tile").count()) > 0);
  erwartet(/^404 POST \/rest\/v1\/rpc\/wartung_liste/, "… die Abfrage lieferte wirklich 404");
  await abmelden();
  await p.route("**/rest/v1/rpc/wartung_faellig", (route) => route.fulfill({ status: 404, contentType: "application/json", body: '{"code":"PGRST202","message":"Could not find the function public.wartung_faellig"}' }));
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant"); await p.waitForTimeout(500);
  ok("Rückfall (Solarmaa): Liste ohne Wartungspillen, ohne Fehler", (await p.locator(".p-wt").count()) === 0 && (await p.isHidden("#listErr")) && (await p.locator(".plant").count()) > 1);
  erwartet(/^404 POST \/rest\/v1\/rpc\/wartung_faellig/, "… Fälligkeiten lieferten 404");
  await oeffne(W); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Rückfall (Solarmaa): ohne Funktion keine Karte, kein Fehler", (await p.isHidden("#pWartung")) && (await p.isHidden("#wtErr")));
  erwartet(/^404 POST \/rest\/v1\/rpc\/wartung_liste/, "… auch hier 404");
  await p.unroute("**/rest/v1/rpc/wartung_liste"); await p.unroute("**/rest/v1/rpc/wartung_faellig");
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^404 POST \/rest\/v1\/rpc\/wartung_faellig/.test(a)));     // Liste frischt im Takt auf
  // anderer Fehler der Fälligkeiten: Hinweis statt «nichts fällig»
  await p.route("**/rest/v1/rpc/wartung_faellig", (route) => route.fulfill({ status: 500, contentType: "application/json", body: '{"message":"Zeitüberschreitung"}' }));
  await zurListe(); await p.waitForFunction(() => /Wartungsstand konnte nicht geladen werden/.test(document.getElementById("summary").textContent));
  ok("Fälligkeiten scheitern (500): Hinweis in der Liste, keine Pillen, Liste geladen", (await p.locator(".p-wt").count()) === 0 && (await p.locator(".plant").count()) > 1 && (await p.isHidden("#listErr")));
  erwartet(/^500 POST \/rest\/v1\/rpc\/wartung_faellig/, "… die Abfrage lieferte wirklich 500");
  await pruefen("Liste mit Hinweis zum Wartungsstand");
  await p.unroute("**/rest/v1/rpc/wartung_faellig");
  await oeffne(W);

  // Wechsel während die Liste von W lädt: erscheint nicht bei A
  const langsamW = async (route) => { if ((route.request().postData() || "").includes(wId)) await new Promise((res) => setTimeout(res, 2500)); await route.continue().catch(() => {}); };
  await zurListe();
  await p.route("**/rest/v1/rpc/wartung_liste", langsamW);
  await oeffne(W); await zurListe(); await oeffne(A);
  await p.waitForSelector("#pWartung:not([hidden])");
  await p.waitForTimeout(3000);
  ok("verspätete Liste von W erscheint nicht bei A", (await p.textContent("#pName")) === A && /Noch keine Wartungsarbeiten/.test(await p.textContent("#wtListe"))
    && !/Reinigung|Anlagecheck/.test(await p.textContent("#wtListe")));
  // Abmelden, während die Liste lädt
  await zurListe(); await oeffne(W);
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(3000);
  await p.unroute("**/rest/v1/rpc/wartung_liste", langsamW);
  const wtRest = await p.evaluate(() => ({ liste: document.getElementById("wtListe").textContent, karte: document.getElementById("pWartung").hidden, plants: document.getElementById("plants").textContent }));
  ok("Abmelden während die Wartung lädt: nichts davon im Dokument", wtRest.liste === "" && wtRest.karte && wtRest.plants === "", JSON.stringify(wtRest));
  await wieFrisch("nach dem Abmelden aus der Wartung");
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));
  // Abmelden mit offenem Formular: Eingaben weg
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant"); await oeffne(W);
  await p.waitForSelector("#wtHinweis:not([hidden])");
  ok("Solarmaa ohne Zwei-Faktor: interne Arbeit verborgen, Hinweis darauf", (await p.$$eval("#wtListe li b", (bs) => bs.map((b) => b.textContent))).join(",") === "Reinigung"
    && (await p.textContent("#wtHinweis")).endsWith(" Weitere interne Arbeiten nach der Zwei-Faktor-Bestätigung sichtbar.") && !(await p.textContent("#wtListe")).includes("Anlagecheck"));
  await p.waitForSelector("#fMfa:not([hidden])"); await p.fill("#mfaCode", "424242"); await p.tap("#fMfa button[type=submit]");
  await p.waitForSelector("#wtNeu:not([hidden])"); await p.waitForFunction(() => /Anlagecheck/.test(document.getElementById("wtListe").textContent));
  ok("nach Zwei-Faktor: interne Arbeit sichtbar, kein Hinweis", (await p.isHidden("#wtHinweis")));
  await zeileW("Reinigung").locator('button[data-aktion="erledigt"]').tap(); await p.fill("#wtBemerkung", "geheime Notiz");
  await abmelden();
  ok("Abmelden mit offenem Formular: Eingaben und Formular weg", (await p.inputValue("#wtBemerkung")) === "" && (await p.inputValue("#wtDatum")) === "" && (await p.isHidden("#fWtErledigt")));
  await wieFrisch("nach dem Abmelden mit offenem Wartungsformular");
  p.off("request", wtMit);
  sql(`delete from public.anlagen where id in ('${wId}', '${w2Id}')`);

  // ================================================================ Stufe 4, Teil 4: Nachrichten
  schritt = "Nachrichten";
  const N1 = "Nachrichten-Anlage", N2 = "Nachrichten Zweitanlage";
  sql(`${alsChef} select public.anlage_anlegen('${N1}'); select public.anlage_anlegen('${N2}')`);
  const n1Id = sql(`select id from public.anlagen where name = '${N1}'`), n2Id = sql(`select id from public.anlagen where name = '${N2}'`);
  sql(`${alsChef} select public.mitglied_setzen('${n1Id}', 'kunde@example.ch'); select public.mitglied_setzen('${n2Id}', 'kunde@example.ch')`);
  const nmAnfragen = [];
  const nmMit = (rq) => { if (/rpc\/nachricht/.test(rq.url())) nmAnfragen.push(`${new URL(rq.url()).pathname.split("/").pop()} ${rq.postData() || ""}`); };
  p.on("request", nmMit);
  const nmListePille = async (name) => (await p.locator(`.plant:has-text("${name}") .p-nm .pill`).allTextContents()).map((t) => t.trim()).join(" | ");
  const nmZeilen = () => p.$$eval("#nmVerlauf li.nm", (lis) => lis.map((li) => `${li.querySelector("b").textContent}|${li.querySelector(".nm-text").textContent}${li.querySelector(".pill") ? "|neu" : ""}`));
  const nmAnzahl = (anl, text) => sql(`select count(*) from public.nachrichten where anlage_id = '${anl}' and text = '${text.replace(/'/g, "''")}'`);
  const nmOeffnen = async () => { await p.waitForSelector("#nmKopf:not([hidden])"); await p.tap("#nmOeffnen"); await p.waitForSelector("#nmBox:not([hidden]) #nmVerlauf li"); };
  const nmFehlerText = async (muster) => { await p.waitForFunction((m) => !document.getElementById("nmErr").hidden && new RegExp(m).test(document.getElementById("nmErr").textContent), muster.source); };

  // Kunde schreibt: Karte, Hinweis, leere Nachricht ohne Anfrage, HTML als Text, Doppelklick sendet einmal
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant");
  await oeffne(N1); await p.waitForSelector("#pNachrichten:not([hidden]) #nmStand:not([hidden])");
  ok("Kunde: Karte «Nachrichten» mit «Keine neuen Nachrichten»", (await p.textContent("#nmStand")) === "Keine neuen Nachrichten" && (await p.isHidden("#nmBox")));
  await nmOeffnen();
  ok("Kunde: leerer Verlauf, Hinweis ohne Versprechen einer Reaktionszeit, Zähler",
    (await p.textContent("#nmVerlauf")) === "Noch keine Nachrichten" && (await p.textContent("#nmInfo")) === "Ihre Nachricht geht an Solarmaa. Die Antwort erscheint hier; Sie erhalten keine E-Mail."
    && /^0 \/ 4['’]000 Zeichen$/.test(await p.textContent("#nmZaehler")), await p.textContent("#nmZaehler"));
  await pruefen("Nachrichten offen (Kunde)");
  nmAnfragen.length = 0;
  await p.fill("#nmText", "   \n  "); await p.tap("#nmSenden");
  await nmFehlerText(/^Bitte eine Nachricht eingeben/);
  ok("nur Leerzeichen: Meldung ohne Anfrage", !nmAnfragen.some((a) => /nachricht_senden/.test(a)));
  const boese = '<img src=x onerror="window.xss = 1">Hallo\n<a href="javascript:window.xss = 2">Link</a> javascript:alert(1) https://example.ch';
  await p.fill("#nmText", boese); await p.tap("#nmSenden");
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 1);
  ok("HTML, <img onerror> und javascript: erscheinen als Text, keine Elemente, keine Links",
    (await p.locator("#nmVerlauf img, #nmVerlauf a").count()) === 0 && (await p.evaluate(() => window.xss)) === undefined
    && (await p.textContent("#nmVerlauf .nm-text")) === boese && (await p.$eval("#nmVerlauf .nm-text", (e) => getComputedStyle(e).whiteSpace)) === "pre-wrap");
  ok("eigene Nachricht als «Sie», Feld geleert, Meldung", (await nmZeilen())[0] === `Sie|${boese}` && (await p.inputValue("#nmText")) === "" && (await p.textContent("#nmMsg")) === "Gesendet.");
  ok("in der Datenbank genau einmal in der richtigen Anlage", nmAnzahl(n1Id, boese) === "1" && nmAnzahl(n2Id, boese) === "0");
  // Doppelklick (langsame Antwort): eine Anfrage, eine Nachricht
  const langsamSenden = async (route) => { await new Promise((res) => setTimeout(res, 1500)); await route.continue().catch(() => {}); };
  await p.route("**/rest/v1/rpc/nachricht_senden", langsamSenden);
  nmAnfragen.length = 0;
  await p.fill("#nmText", "Doppelt getippt");
  await p.dblclick("#nmSenden");
  ok("während des Sendens: Knopf gesperrt", await p.isDisabled("#nmSenden"));
  await p.evaluate(() => { const f = document.getElementById("fNm"); f.requestSubmit(); f.requestSubmit(); });     // auch am gesperrten Knopf vorbei
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 2);
  ok("Doppelklick sendet einmal", nmAnfragen.filter((a) => /nachricht_senden/.test(a)).length === 1 && nmAnzahl(n1Id, "Doppelt getippt") === "1" && !(await p.isDisabled("#nmSenden")),
    JSON.stringify(nmAnfragen));
  await p.unroute("**/rest/v1/rpc/nachricht_senden", langsamSenden);
  // Zähler: ab 3800 markiert; gezählt wird wie in der Datenbank (Zeichen, nicht UTF-16-Einheiten)
  const nmVoll = async () => (await p.getAttribute("#nmZaehler", "class") || "").includes("nm-voll");
  await p.fill("#nmText", "x".repeat(3799));
  ok("Zähler: 3’799 noch nicht markiert", /^3['’]799 \/ 4['’]000 Zeichen$/.test(await p.textContent("#nmZaehler")) && !(await nmVoll()));
  await p.fill("#nmText", "x".repeat(3800));
  ok("Zähler zeigt 3’800 von 4’000 und warnt (ab 3800)", /^3['’]800 \/ 4['’]000 Zeichen$/.test(await p.textContent("#nmZaehler")) && (await nmVoll()));
  await p.fill("#nmText", "😀".repeat(2500));
  ok("Emoji zählen als ein Zeichen (wie char_length): 2’500, nichts gekürzt, kein Hinweis",
    /^2['’]500 \/ 4['’]000 Zeichen$/.test(await p.textContent("#nmZaehler")) && (await p.inputValue("#nmText")) === "😀".repeat(2500) && !/Höchstens/.test(await p.textContent("#nmMsg")),
    await p.textContent("#nmZaehler"));
  await p.fill("#nmText", "x".repeat(3999) + "😀😀");
  ok("über 4’000 Zeichen eingefügt: auf 4’000 gekürzt (Emoji ganz), Hinweis",
    (await p.inputValue("#nmText")) === "x".repeat(3999) + "😀" && /^4['’]000 \/ 4['’]000 Zeichen$/.test(await p.textContent("#nmZaehler"))
    && /^Höchstens 4['’]000 Zeichen – der Rest des eingefügten Textes wurde nicht übernommen\.$/.test(await p.textContent("#nmMsg")) && (await p.isVisible("#nmMsg")), await p.textContent("#nmMsg"));
  // Einfügen am Anfang eines fast vollen Feldes: gekürzt wird der eingefügte Text, das eigene Ende bleibt
  const einf = await p.evaluate(() => {
    const t = document.getElementById("nmText");
    t.value = "y".repeat(3950) + "ENDE"; t.setSelectionRange(0, 0);
    t.value = "z".repeat(100) + t.value; t.setSelectionRange(100, 100);
    t.dispatchEvent(new Event("input", { bubbles: true }));
    return { v: t.value, c: t.selectionStart };
  });
  ok("Einfügen am Anfang: Ende des eigenen Textes bleibt, Überschuss aus dem eingefügten Teil entfernt",
    [...einf.v].length === 4000 && einf.v.endsWith("ENDE") && einf.v.startsWith("z".repeat(46) + "y") && einf.c === 46, JSON.stringify({ l: einf.v.length, c: einf.c, a: einf.v.slice(0, 50), e: einf.v.slice(-6) }));
  await p.fill("#nmText", "x".repeat(5000));
  ok("5’000 Zeichen eingefügt: 4’000 bleiben", [...(await p.inputValue("#nmText"))].length === 4000);
  await p.fill("#nmText", "");
  await abmelden();

  // Solarmaa: ohne Zwei-Faktor kein Zeichen «neu» und kein Verlauf; nach Bestätigung in der Liste «neu»
  await anmelden("chef@solarmaa.ch"); await p.waitForSelector(".plant"); await p.waitForSelector("#fListMfa:not([hidden])");
  ok("Solarmaa ohne Zwei-Faktor: kein «neu» in der Liste", (await nmListePille(N1)) === "");
  await p.fill("#listMfaCode", "424242"); await p.tap("#fListMfa button[type=submit]");
  await p.waitForFunction((n) => /neue Nachricht/.test(document.querySelector(`.plant[data-id="${n}"] .p-nm`)?.textContent || ""), n1Id);
  ok("nach Zwei-Faktor in der Liste: «2 neue Nachrichten» bei der Anlage, nicht bei der zweiten", (await nmListePille(N1)) === "2 neue Nachrichten" && (await nmListePille(N2)) === "");
  await pruefen("Liste mit neuen Nachrichten (Solarmaa)");
  await oeffne(N1); await p.waitForFunction(() => document.getElementById("nmStand").textContent === "2 neue Nachrichten");
  await nmOeffnen(); await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 2);
  ok("Solarmaa sieht die E-Mail des Kunden und «neu»", JSON.stringify(await nmZeilen()) === JSON.stringify([`kunde@example.ch|${boese}|neu`, "kunde@example.ch|Doppelt getippt|neu"]), JSON.stringify(await nmZeilen()));
  ok("Hinweis für Solarmaa: keine E-Mail an den Kunden", /keine E-Mail/.test(await p.textContent("#nmInfo")));
  for (let i = 0; i < 30 && sql(`select count(*) from public.nachrichten where anlage_id = '${n1Id}' and gelesen_solarmaa_am is null`) !== "0"; i++) await p.waitForTimeout(100);
  ok("Öffnen markiert die Nachrichten der Kunden als gelesen", sql(`select count(*) from public.nachrichten where anlage_id = '${n1Id}' and gelesen_solarmaa_am is null`) === "0");
  await p.fill("#nmText", "Antwort von Solarmaa:\n  Zeile zwei"); await p.tap("#nmSenden");
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 3);
  ok("Antwort steht als «Sie» am Ende, Zeilenumbruch erhalten", (await nmZeilen())[2] === "Sie|Antwort von Solarmaa:\n  Zeile zwei");
  await pruefen("Nachrichten offen (Solarmaa)");
  await zurListe(); await p.waitForTimeout(300);
  ok("Solarmaa: nach dem Lesen kein «neu» mehr in der Liste", (await nmListePille(N1)) === "");
  await abmelden();

  // Kunde sieht die Antwort als «neu», Absender nur «Solarmaa»
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant");
  await p.waitForFunction((n) => /1 neue Nachricht/.test(document.querySelector(`.plant[data-id="${n}"] .p-nm`)?.textContent || ""), n1Id);
  ok("Kunde: «1 neue Nachricht» in der Liste", (await nmListePille(N1)) === "1 neue Nachricht" && (await nmListePille(N2)) === "");
  await oeffne(N1); await p.waitForFunction(() => document.getElementById("nmStand").textContent === "1 neue Nachricht");
  await nmOeffnen(); await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 3);
  ok("Kunde: Antwort von «Solarmaa» mit «neu», eigene als «Sie»", JSON.stringify((await nmZeilen()).map((z) => z.split("|")[0] + (z.endsWith("|neu") ? "+neu" : ""))) === JSON.stringify(["Sie", "Sie", "Solarmaa+neu"]));
  ok("Kunde: keine E-Mail von Solarmaa im Dokument", !(await p.content()).includes("chef@solarmaa.ch"));
  for (let i = 0; i < 30 && sql(`select count(*) from public.nachrichten where anlage_id = '${n1Id}' and gelesen_kunde_am is null and von_solarmaa`) !== "0"; i++) await p.waitForTimeout(100);
  ok("Kunde: Öffnen markiert die Antwort als gelesen", sql(`select count(*) from public.nachrichten where anlage_id = '${n1Id}' and gelesen_kunde_am is null and von_solarmaa`) === "0");
  // lange Wörter und schmale Anzeige
  sql(`insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text) values ('${n1Id}', false, '00000000-0000-0000-0000-000000000002', 'kunde@example.ch', '${"Seriennummer".repeat(30)}')`);
  await p.fill("#nmText", "Entwurf"); await p.setViewportSize({ width: 320, height: 640 });
  await zurListe(); await oeffne(N1); await nmOeffnen();
  ok("Entwurf beim Verlassen der Anlage verworfen", (await p.inputValue("#nmText")) === "");
  await pruefen("Nachrichten auf 320 px mit langem Wort");
  await p.setViewportSize(devices["iPhone 13"].viewport);
  await pruefen("Nachrichten auf 390 px");

  // Senden während des Anlagenwechsels: landet in der Anlage, in der geschrieben wurde, nie in der neuen
  await p.route("**/rest/v1/rpc/nachricht_senden", langsamSenden);
  await p.fill("#nmText", "Für die erste Anlage"); await p.tap("#nmSenden");
  await zurListe(); await oeffne(N2); await nmOeffnen();
  await p.waitForTimeout(2500);
  ok("Wechsel während des Sendens: Nachricht nur in der ersten Anlage, zweite leer und ohne Entwurf",
    nmAnzahl(n1Id, "Für die erste Anlage") === "1" && sql(`select count(*) from public.nachrichten where anlage_id = '${n2Id}'`) === "0"
    && (await p.inputValue("#nmText")) === "" && (await p.textContent("#nmVerlauf")) === "Noch keine Nachrichten" && (await p.isHidden("#nmMsg")) && !(await p.isDisabled("#nmSenden")));
  // Abmelden während des Sendens: nichts bleibt im Dokument
  await p.fill("#nmText", "Beim Abmelden"); await p.tap("#nmSenden");
  await p.tap("#logout"); await p.waitForSelector("#vLogin:not([hidden])");
  await p.waitForTimeout(2500);
  await p.unroute("**/rest/v1/rpc/nachricht_senden", langsamSenden);
  const nmRest = await p.evaluate(() => ({ verlauf: document.getElementById("nmVerlauf").textContent, text: document.getElementById("nmText").value, karte: document.getElementById("pNachrichten").hidden, msg: document.getElementById("nmMsg").textContent }));
  ok("Abmelden während des Sendens: nichts davon im Dokument", nmRest.verlauf === "" && nmRest.text === "" && nmRest.karte && nmRest.msg === "", JSON.stringify(nmRest));
  ok("… höchstens einmal gespeichert, in der richtigen Anlage", Number(nmAnzahl(n2Id, "Beim Abmelden")) <= 1 && nmAnzahl(n1Id, "Beim Abmelden") === "0");
  await wieFrisch("nach dem Abmelden während des Sendens");
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^401 /.test(a)));

  // Grenze pro Stunde: verständliche Meldung, Entwurf bleibt
  sql(`insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text) select '${n2Id}', false, '00000000-0000-0000-0000-000000000002', 'kunde@example.ch', 'Grenze ' || i from generate_series(1, 10 - (select count(*)::int from public.nachrichten where anlage_id = '${n2Id}')) i`);
  await anmelden("kunde@example.ch"); await p.waitForSelector(".plant"); await oeffne(N2); await nmOeffnen();
  await p.fill("#nmText", "Eine zu viel"); await p.tap("#nmSenden");
  await nmFehlerText(/^Sie haben in der letzten Stunde schon 10 Nachrichten gesendet\. Bitte später erneut senden; Ihr Text bleibt stehen\.$/);
  erwartet(/^400 POST \/rest\/v1\/rpc\/nachricht_senden/, "Grenze pro Stunde: abgelehnt");
  ok("Grenze: Entwurf bleibt stehen, Knopf wieder frei", (await p.inputValue("#nmText")) === "Eine zu viel" && !(await p.isDisabled("#nmSenden")));
  // Ältere Nachrichten laden: 52 Nachrichten mit derselben Zeit, die Seitengrenze (50) liegt mitten darin
  sql(`delete from public.nachrichten where anlage_id = '${n2Id}';
       insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text, erstellt)
       select '${n2Id}', false, null, 'kunde@example.ch', 'Gleich ' || lpad(i::text, 2, '0'), now() - interval '2 hours' from generate_series(1, 52) i;
       insert into public.nachrichten (anlage_id, von_solarmaa, autor, autor_email, text, erstellt)
       values ('${n2Id}', true, null, 'chef@solarmaa.ch', 'Neueste von Solarmaa', now() - interval '1 hour')`);
  await zurListe(); await oeffne(N2); await nmOeffnen();
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 50);
  ok("Verlauf: 50 Nachrichten, «Ältere Nachrichten laden» sichtbar", (await p.isVisible("#nmAelter")));
  await pruefen("Nachrichten mit «Ältere Nachrichten laden»");
  nmAnfragen.length = 0;
  await p.tap("#nmAelter");
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 53, null, { timeout: 5000 }).catch(() => {});
  const nmAlle = await nmZeilen();
  ok("Ältere laden bei gleicher Zeit an der Seitengrenze: alle 53, keine doppelt, Knopf weg",
    nmAlle.length === 53 && new Set(nmAlle).size === 53 && nmAlle[52].startsWith("Solarmaa|Neueste von Solarmaa") && (await p.isHidden("#nmAelter")), `${nmAlle.length}`);
  ok("… die Seite gibt Zeit und id der ältesten gezeigten Nachricht mit", nmAnfragen.some((a) => /^nachrichten_liste .*"p_vor":.*"p_vor_id":"[0-9a-f-]{36}"/.test(a)), JSON.stringify(nmAnfragen));
  // Absender fehlt in der Antwort: «Kunde» bzw. «Solarmaa» statt «–»
  const ohneAbsender = async (route) => {
    const r = await route.fetch(); const d = await r.json();
    (d.nachrichten || []).forEach((x) => { delete x.absender; });
    await route.fulfill({ response: r, json: d });
  };
  await p.route("**/rest/v1/rpc/nachrichten_liste", ohneAbsender);
  await zurListe(); await oeffne(N2); await nmOeffnen();
  await p.waitForFunction(() => document.querySelectorAll("#nmVerlauf li.nm").length === 50);
  const nmWer = new Set((await nmZeilen()).map((z) => z.split("|")[0]));
  ok("ohne Absender: «Kunde» bzw. «Solarmaa», nie «–»", nmWer.size === 2 && nmWer.has("Kunde") && nmWer.has("Solarmaa"), JSON.stringify([...nmWer]));
  await p.unroute("**/rest/v1/rpc/nachrichten_liste", ohneAbsender);
  // fremde Anlage direkt: abgelehnt
  const fremdId = sql(`select id from public.anlagen where name = '${A}'`);
  sql(`${alsChef} select public.mitglied_setzen('${fremdId}', 'kunde@example.ch', true)`);
  r = await direkt("/rest/v1/rpc/nachricht_senden", { p_anlage: fremdId, p_text: "fremd" });
  ok("Kunde: Senden in eine fremde Anlage direkt abgelehnt", r.status === 403, JSON.stringify(r));
  erwartet(/^403 POST \/rest\/v1\/rpc\/nachricht_senden/, "… als Fehlantwort gesehen");
  sql(`${alsChef} select public.mitglied_setzen('${fremdId}', 'kunde@example.ch')`);
  // Rückfall: Datenbank ohne Nachrichten (404)
  await p.route("**/rest/v1/rpc/nachrichten_ungelesen", (route) => route.fulfill({ status: 404, contentType: "application/json", body: '{"code":"PGRST202","message":"Could not find the function public.nachrichten_ungelesen"}' }));
  await zurListe(); await p.waitForTimeout(500);
  ok("Rückfall: Liste ohne «neu», ohne Fehler", (await p.locator(".p-nm").count()) === 0 && (await p.isHidden("#listErr")) && !/Nachrichten/.test(await p.textContent("#summary")));
  await oeffne(N1); await p.waitForSelector("#pNow .tile"); await p.waitForTimeout(800);
  ok("Rückfall: ohne Funktion keine Karte, Anlage sonst intakt", (await p.isHidden("#pNachrichten")) && (await p.locator("#pToday .tile").count()) > 0);
  antworten.splice(0, antworten.length, ...antworten.filter((a) => !/^404 POST \/rest\/v1\/rpc\/nachrichten_ungelesen/.test(a)));
  await p.unroute("**/rest/v1/rpc/nachrichten_ungelesen");
  await pruefen("Rückfall Nachrichten");
  await abmelden();
  p.off("request", nmMit);
  sql(`delete from public.anlagen where id in ('${n1Id}', '${n2Id}')`);

  // ---------------------------------------------------------------- Ältere Token-Erneuerung überschreibt Zwei-Faktor nicht
  const ctx2 = await browser.newContext({ ...devices["iPhone 13"] });
  const q = await ctx2.newPage();
  await q.clock.install();
  await q.goto(URL_ + "/"); await q.waitForSelector("#vLogin:not([hidden])");
  await q.fill("#email", "chef@solarmaa.ch"); await q.fill("#pw", PW); await q.tap("#loginBtn");
  await q.waitForSelector(".plant"); await q.tap(`.plant:has-text("${A}")`); await q.waitForSelector("#fMfa:not([hidden])");
  let erneuert = 0;
  await q.route(/\/auth\/v1\/token\?grant_type=refresh_token/, async (route) => {
    if (erneuert++ === 0) await new Promise((res) => setTimeout(res, 4000));          // die erste Erneuerung ist langsam
    await route.continue().catch(() => {});
  });
  await q.clock.fastForward("01:00:00");             // Sitzung gilt als abgelaufen
  await q.evaluate(() => window.dispatchEvent(new Event("resize")));                    // löst eine Abfrage samt Erneuerung aus
  for (let i = 0; i < 50 && erneuert === 0; i++) await q.waitForTimeout(100);
  ok("eine Erneuerung der Sitzung läuft", erneuert >= 1);
  await q.fill("#mfaCode", "424242"); await q.tap("#fMfa button[type=submit]");
  await q.waitForSelector("#mfaOk:not([hidden])", { timeout: 15000 });
  await q.waitForTimeout(5000);                      // die langsame Erneuerung ist längst zurück
  const stufe = await q.evaluate(() => { const t = JSON.parse(localStorage.getItem("sm_portal")).access.split(".")[1]; return JSON.parse(atob(t.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (t.length % 4)) % 4))).aal; });
  ok("nach Zwei-Faktor und verspäteter Erneuerung gilt weiterhin aal2", stufe === "aal2", stufe);
  // (Die Knöpfe sind hier gesperrt, weil die Anlage nach dem Zeitsprung als offline gilt; massgebend ist die Stufe.)
  ok("… und die Seite zeigt Zwei-Faktor bestätigt", (await q.isVisible("#mfaOk")) && !/Zwei-Faktor/.test(await q.textContent("#fernHinweis")));
  await ctx2.close();

  // ---------------------------------------------------------------- Abmelden während einer hängenden Erneuerung
  const ctx3 = await browser.newContext({ ...devices["iPhone 13"] });
  const w = await ctx3.newPage();
  await w.clock.install();
  await w.goto(URL_ + "/"); await w.waitForSelector("#vLogin:not([hidden])");
  const wAnmelden = async (mail) => { await w.waitForSelector("#vLogin:not([hidden])"); await w.fill("#email", mail); await w.fill("#pw", PW); await w.tap("#loginBtn"); };
  await wAnmelden("chef@solarmaa.ch");
  await w.waitForSelector(".plant"); await w.tap(`.plant:has-text("${A}")`); await w.waitForSelector("#fMfa:not([hidden])");
  await w.fill("#mfaCode", "424242"); await w.tap("#fMfa button[type=submit]"); await w.waitForSelector("#mfaOk:not([hidden])");
  const gesendetW = [];
  w.on("request", (r) => { if (/anlage_token_neu|befehl_anlegen|mitglied_setzen/.test(r.url())) gesendetW.push(`${r.url()} ${r.headers().authorization || ""}`); });
  await w.route(/\/auth\/v1\/token\?grant_type=refresh_token/, async (route) => { await new Promise((res) => setTimeout(res, 3000)); await route.continue().catch(() => {}); });
  await w.clock.fastForward("01:00:00");             // Sitzung gilt als abgelaufen: der nächste Aufruf erneuert (langsam)
  const vorherW = hashA();
  await w.tap("#tokenNew"); await w.tap("#tokenNew");  // «Neuer Pi-Token» wartet auf die Erneuerung
  await w.tap("#logout");
  await wAnmelden("kunde@example.ch"); await w.waitForSelector("#pNow .tile");
  await w.waitForTimeout(4500);                      // die alte Erneuerung ist zurück
  ok("nach Abmelden und neuer Anmeldung geht der alte Auftrag nicht hinaus", gesendetW.length === 0, JSON.stringify(gesendetW));
  ok("… der Token der Anlage ist unverändert", hashA() === vorherW);
  ok("… die neue Anmeldung bleibt bestehen", (await w.isVisible("#pNow")) && (await w.evaluate(() => !!localStorage.getItem("sm_portal"))));
  await ctx3.close();
  await browser.close();
  fs.rmSync(piDir, { recursive: true, force: true });
})().catch(async (e) => {
  console.log(`FEHLGESCHLAGEN (nach «${schritt}»): ${e.message}`);
  try {       // Stand der Seite zur Fehlersuche
    console.log(await seite.evaluate(() => ["fernErr", "fernMsg", "fernHinweis", "mfaErr", "memErr", "loginErr"].map((id) => `${id}: ${document.getElementById(id).hidden ? "(versteckt)" : document.getElementById(id).textContent}`).join("\n")
      + "\nBefehle: " + [...document.querySelectorAll("#fernBefehle li")].map((li) => li.textContent.replace(/\s+/g, " ").slice(0, 120)).join(" | ")));
  } catch (e2) { /* Seite schon zu */ }
  if (browser) await browser.close();
  process.exit(1);
});
