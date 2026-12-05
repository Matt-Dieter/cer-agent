// Diagnostic réservé au cron (x-cron-secret) : cours récemment ouverts par un étudiant et état de leurs devoirs.
// Corps : { etudiant, jours = 14 }. Lecture seule (get_submission_status peut créer une remise vide « new » côté Moodle).
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
const MOODLE = "https://moodle.icam-afrique.com";
async function ws(jeton: string, f: string, a: Record<string, string> = {}) {
  const r = await fetch(`${MOODLE}/webservice/rest/server.php`, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ wstoken: jeton, wsfunction: f, moodlewsrestformat: "json", ...a }) });
  return await r.json();
}
const iso = (t?: number) => t ? new Date(t * 1000).toISOString().slice(0, 16) : null;
Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: ok } = await admin.rpc("serveur_verifier_cron", { p_secret: req.headers.get("x-cron-secret") ?? "" });
  if (ok !== true) return new Response("{}", { status: 401 });
  const { etudiant, jours = 14 } = await req.json();
  const { data: jeton } = await admin.rpc("serveur_lire_jeton", { p_etudiant: etudiant });
  const info = await ws(jeton, "core_webservice_get_site_info");
  // deno-lint-ignore no-explicit-any
  const cours = (await ws(jeton, "core_enrol_get_users_courses", { userid: String(info.userid) })) as any[];
  const limite = Date.now() / 1000 - jours * 86400;
  const recents = new Map(cours.filter((c) => (c.lastaccess ?? 0) >= limite).map((c) => [c.id, c]));
  const devoirs = (await ws(jeton, "mod_assign_get_assignments")).courses ?? [];
  // Événements du calendrier : ils portent les dates propres à l'étudiant (prolongations, dérogations de groupe)
  const evts = new Map<number, number>();
  try {
    const cal = await ws(jeton, "core_calendar_get_action_events_by_timesort", { timesortfrom: String(Math.floor(Date.now() / 1000) - 60 * 86400), limitnum: "50" });
    for (const e of cal.events ?? []) if (e.modulename === "assign") evts.set(e.instance, e.timesort);
  } catch { /* facultatif */ }
  const sortie = [];
  for (const c of devoirs) {
    if (!recents.has(c.id)) continue;
    const rc = recents.get(c.id);
    for (const d of c.assignments) {
      const st = await ws(jeton, "mod_assign_get_submission_status", { assignid: String(d.id) });
      const la = st?.lastattempt ?? {};
      const s = la.submission ?? {};
      sortie.push({ cours: c.fullname, devoir: d.name, cmid: d.cmid, debut_cours: iso(rc.startdate), acces: iso(rc.lastaccess),
        ouverture: iso(d.allowsubmissionsfromdate), echeance: iso(d.duedate), cutoff: iso(d.cutoffdate), calendrier: iso(evts.get(d.id)),
        statut: s.status ?? null, modifie: iso(s.timemodified), peut_modifier: la.caneditowner ?? null, peut_remettre: la.cansubmit ?? null,
        echeance_etudiant: iso(st?.assignmentdata?.duedate ?? undefined) });
    }
  }
  return new Response(JSON.stringify({ devoirs: sortie }), { headers: { "Content-Type": "application/json" } });
});
