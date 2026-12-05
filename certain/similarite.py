"""Compare les versions .docx d'un même prosit deux à deux et mesure leur ressemblance.

    python certain/similarite.py travail/<prosit_id>

Pour chaque paire : part des paragraphes (partie II à conclusion, cellules de tableaux comprises ; partie I et bibliographie
exclues, elles peuvent être identiques) qui ressemblent à plus de 0,75 à un paragraphe de l'autre version. Seuil du skill : moins de 12 %.
Ne juge pas les faits : à relire à part (verdicts, chiffres, sources identiques).
"""
import difflib, itertools, re, sys
from pathlib import Path
import docx
import docx.table, docx.text.paragraph

SEUIL_PARAGRAPHE, SEUIL_PART = 0.75, 0.12


def paragraphes(chemin):
    """Texte de la partie II à la conclusion, dans l'ordre du document (paragraphes et cellules de tableaux)."""
    d = docx.Document(chemin)
    blocs, dedans = [], False
    for el in d.element.body.iterchildren():
        if el.tag.endswith("}p"):
            textes = [docx.text.paragraph.Paragraph(el, d).text]
        elif el.tag.endswith("}tbl"):
            t = docx.table.Table(el, d)
            textes = list(dict.fromkeys(c.text for r in t.rows for c in r.cells))
        else:
            continue
        for brut in textes:
            t = re.sub(r"\s+", " ", brut).strip()
            if re.match(r"^(II|2)\.?\s", t) and "RÉALISATION" in t.upper():
                dedans = True
            if re.match(r"^BIBLIOGRAPHIE", t.upper()):
                return blocs
            if dedans and len(t) > 40:      # on ignore titres courts et cellules brèves
                blocs.append(t)
    return blocs


def main(dossier):
    fichiers = sorted(Path(dossier).glob("CER_*.docx"))
    if len(fichiers) < 2:
        print("Moins de deux versions : rien à comparer.")
        return 0
    textes = {f.name: paragraphes(f) for f in fichiers}
    pire, ok = 0.0, True
    for a, b in itertools.combinations(textes, 2):
        pa, pb = textes[a], textes[b]
        if not pa or not pb:
            print(f"{a} / {b} : partie II introuvable, contrôle impossible")
            ok = False
            continue
        proches = sum(1 for x in pa if max(difflib.SequenceMatcher(None, x, y).ratio() for y in pb) > SEUIL_PARAGRAPHE)
        part = proches / len(pa)
        globale = difflib.SequenceMatcher(None, " ".join(pa), " ".join(pb), autojunk=False).ratio()
        pire = max(pire, part)
        verdict = "OK" if part < SEUIL_PART else "TROP PROCHES : réécrire la version la plus proche"
        ok = ok and part < SEUIL_PART
        print(f"{a}  ↔  {b}\n   paragraphes semblables : {proches}/{len(pa)} ({part:.0%}) | ressemblance globale : {globale:.2f} | {verdict}")
    print(f"similarite_max : {pire:.2f}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]) if len(sys.argv) == 2 else print(__doc__) or 2)
