<# :
@echo off
rem ==========================================
rem  Mini Rider - Fahrrad-Physikspiel mit Strecken-Editor (960 x 540)
rem  Fahren: Pfeiltasten oder WASD, Z umdrehen, Enter Checkpoint, R von vorn
rem  Bauen:  Tab wechselt, Q Stift, W Linie, E Radierer, 1-5 Objekte
rem  F2 = Fahrschule: gefuehrtes Tutorial zum Fahren und Bauen, F1 = Hilfe
rem  Strecken und Bestzeiten lokal oder im gemeinsamen Ordner, Einstellung siehe $status unten
rem  Fenster verschieben: obere Leiste ziehen, Esc = Beenden
rem ==========================================
set "SELF=%~f0"
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Invoke-Expression ([IO.File]::ReadAllText($env:SELF))"
exit /b
#>

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# ---------- Einstellungen ----------
# Gemeinsamer Ordner, ueber den ihr Strecken und Bestzeiten teilt. Darin entsteht
# der Unterordner Rider mit allen Strecken (.rider) und Bestzeiten (.zeiten).
# Zum Teilen hier einen Ordner eintragen, auf den alle Lese- und Schreibrechte
# haben, zum Beispiel:
#   $status = '\\server\freigabe\Spiele'
# Leer lassen = alles wird lokal gespeichert (siehe $lokal).
$status = ''

# lokaler Ordner, wenn kein gemeinsamer Ordner eingetragen oder erreichbar ist
$lokal = [IO.Path]::Combine($env:APPDATA, 'MiniRider')

# Name in der Bestenliste (z. B. 'Alex' eintragen)
$meinName = $env:USERNAME

# ---------- Spiel (C#, wird beim Start einmal kompiliert) ----------
$code = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Windows.Forms;

// ================= Strecke: Linien und Objekte =================
public struct Seg
{
    public float X1, Y1, X2, Y2;
    public bool Deko;                   // Landschaftslinie: nur Optik, keine Kollision
    public Seg(float x1, float y1, float x2, float y2, bool deko) { X1 = x1; Y1 = y1; X2 = x2; Y2 = y2; Deko = deko; }
}

public class Objekt
{
    public int Art;                     // 0 Stern, 1 Checkpoint, 2 Boost, 3 Bombe
    public float X, Y, W;               // W = Richtung des Boosts
    public Objekt(int art, float x, float y, float w) { Art = art; X = x; Y = y; W = w; }
    public Objekt Kopie() { return new Objekt(Art, X, Y, W); }
}

public class Strecke
{
    public string Name = "Neue Strecke", Autor = "", Datei;
    public bool Eingebaut;
    public List<Seg> Linien = new List<Seg>();
    public List<Objekt> Objekte = new List<Objekt>();
    public float StartX, StartY = -14f;
    static readonly CultureInfo INV = CultureInfo.InvariantCulture;

    public Strecke Kopie()
    {
        Strecke s = new Strecke();
        s.Name = Name; s.Autor = Autor; s.Datei = Datei; s.Eingebaut = Eingebaut;
        s.Linien = new List<Seg>(Linien);
        foreach (Objekt o in Objekte) s.Objekte.Add(o.Kopie());
        s.StartX = StartX; s.StartY = StartY;
        return s;
    }

    public int Sterne { get { int n = 0; foreach (Objekt o in Objekte) if (o.Art == 0) n++; return n; } }

    // zusammenhaengender Linienzug aus Punktpaaren
    public void Zug(bool deko, params float[] p)
    {
        for (int i = 0; i + 3 < p.Length; i += 2) Linien.Add(new Seg(p[i], p[i + 1], p[i + 2], p[i + 3], deko));
    }

    // Kurve y = f(x) als Linienzug
    public void Kurve(float x0, float x1, float schritt, Func<float, float> f)
    {
        float lx = x0, ly = f(x0);
        for (float x = x0 + schritt; x <= x1 + 0.01f; x += schritt)
        {
            float y = f(x);
            Linien.Add(new Seg(lx, ly, x, y, false));
            lx = x; ly = y;
        }
    }

    static string Z(float v) { return v.ToString("0.#", INV); }
    static float F(string s) { return float.Parse(s, INV); }

    public void Speichern(string datei)
    {
        StringBuilder sb = new StringBuilder();
        sb.AppendLine("MINIRIDER 1");
        sb.AppendLine("name=" + Name.Replace("\r", "").Replace("\n", " "));
        sb.AppendLine("autor=" + Autor);
        sb.AppendLine("start=" + Z(StartX) + " " + Z(StartY));
        // aneinanderhaengende Linien als ein Zug speichern (kleinere Datei)
        for (int art = 0; art < 2; art++)
        {
            bool deko = art == 1;
            List<string> zug = null;
            float lx = float.NaN, ly = float.NaN;
            foreach (Seg s in Linien)
            {
                if (s.Deko != deko) continue;
                if (zug != null && Math.Abs(s.X1 - lx) < 0.05f && Math.Abs(s.Y1 - ly) < 0.05f) zug.Add(Z(s.X2) + " " + Z(s.Y2));
                else
                {
                    if (zug != null) sb.AppendLine((deko ? "S " : "P ") + string.Join(" ", zug.ToArray()));
                    zug = new List<string>();
                    zug.Add(Z(s.X1) + " " + Z(s.Y1));
                    zug.Add(Z(s.X2) + " " + Z(s.Y2));
                }
                lx = s.X2; ly = s.Y2;
            }
            if (zug != null) sb.AppendLine((deko ? "S " : "P ") + string.Join(" ", zug.ToArray()));
        }
        foreach (Objekt o in Objekte) sb.AppendLine("O " + o.Art + " " + Z(o.X) + " " + Z(o.Y) + " " + o.W.ToString("0.000", INV));
        File.WriteAllText(datei, sb.ToString(), new UTF8Encoding(false));
        Datei = datei;
        Eingebaut = false;
    }

    public static Strecke Laden(string datei)
    {
        Strecke s = new Strecke();
        s.Datei = datei;
        s.Name = Path.GetFileNameWithoutExtension(datei);
        foreach (string roh in File.ReadAllLines(datei, Encoding.UTF8))
        {
            string z = roh.Trim();
            try { Zeile(s, z); } catch { }   // kaputte Zeile: ueberspringen
        }
        return s;
    }

    static void Zeile(Strecke s, string z)
    {
        {
            if (z.StartsWith("name=")) s.Name = z.Substring(5);
            else if (z.StartsWith("autor=")) s.Autor = z.Substring(6);
            else if (z.StartsWith("start="))
            {
                string[] p = z.Substring(6).Split(' ');
                s.StartX = F(p[0]); s.StartY = F(p[1]);
            }
            else if (z.StartsWith("P ") || z.StartsWith("S "))
            {
                string[] p = z.Substring(2).Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                for (int i = 0; i + 3 < p.Length; i += 2)
                    s.Linien.Add(new Seg(F(p[i]), F(p[i + 1]), F(p[i + 2]), F(p[i + 3]), z[0] == 'S'));
            }
            else if (z.StartsWith("O "))
            {
                string[] p = z.Substring(2).Split(' ');
                s.Objekte.Add(new Objekt(int.Parse(p[0], INV), F(p[1]), F(p[2]), p.Length > 3 ? F(p[3]) : 0f));
            }
        }
    }

    // nur Name und Autor lesen (fuer die Streckenliste)
    public static void Kopf(string datei, out string name, out string autor)
    {
        name = Path.GetFileNameWithoutExtension(datei); autor = "";
        using (StreamReader r = new StreamReader(datei, Encoding.UTF8))
            for (int i = 0; i < 4; i++)
            {
                string z = r.ReadLine();
                if (z == null) break;
                if (z.StartsWith("name=")) name = z.Substring(5);
                if (z.StartsWith("autor=")) autor = z.Substring(6);
            }
    }
}

// ================= Raster fuer schnelle Kollisionssuche =================
public class Raster
{
    const float Z = 64f;
    Dictionary<long, List<int>> zellen = new Dictionary<long, List<int>>();
    int[] marke = new int[0];
    int stempel;

    static long Schl(int x, int y) { return ((long)x << 32) ^ (uint)y; }

    void Rein(int x, int y, int i)
    {
        List<int> l;
        long k = Schl(x, y);
        if (!zellen.TryGetValue(k, out l)) { l = new List<int>(); zellen[k] = l; }
        if (l.Count == 0 || l[l.Count - 1] != i) l.Add(i);
    }

    public void Bauen(List<Seg> linien)
    {
        zellen.Clear();
        marke = new int[linien.Count];
        for (int i = 0; i < linien.Count; i++)
        {
            Seg s = linien[i];
            if (s.Deko) continue;
            int x0 = (int)Math.Floor(Math.Min(s.X1, s.X2) / Z), x1 = (int)Math.Floor(Math.Max(s.X1, s.X2) / Z);
            int y0 = (int)Math.Floor(Math.Min(s.Y1, s.Y2) / Z), y1 = (int)Math.Floor(Math.Max(s.Y1, s.Y2) / Z);
            if ((x1 - x0 + 1) * (y1 - y0 + 1) <= 16)
            {
                for (int x = x0; x <= x1; x++) for (int y = y0; y <= y1; y++) Rein(x, y, i);
            }
            else
            {
                // lange schraege Linie: Zellen entlang der Linie
                float dx = s.X2 - s.X1, dy = s.Y2 - s.Y1;
                float len = (float)Math.Sqrt(dx * dx + dy * dy);
                int n = (int)(len / (Z * 0.5f)) + 1;
                for (int k = 0; k <= n; k++)
                {
                    float t = k / (float)n;
                    int cx = (int)Math.Floor((s.X1 + dx * t) / Z), cy = (int)Math.Floor((s.Y1 + dy * t) / Z);
                    for (int ax = -1; ax <= 1; ax++) for (int ay = -1; ay <= 1; ay++) Rein(cx + ax, cy + ay, i);
                }
            }
        }
    }

    public void Abfrage(float x, float y, float r, List<int> ergebnis)
    {
        ergebnis.Clear();
        stempel++;
        int x0 = (int)Math.Floor((x - r) / Z), x1 = (int)Math.Floor((x + r) / Z);
        int y0 = (int)Math.Floor((y - r) / Z), y1 = (int)Math.Floor((y + r) / Z);
        for (int cx = x0; cx <= x1; cx++)
            for (int cy = y0; cy <= y1; cy++)
            {
                List<int> l;
                if (!zellen.TryGetValue(Schl(cx, cy), out l)) continue;
                foreach (int i in l)
                    if (marke[i] != stempel) { marke[i] = stempel; ergebnis.Add(i); }
            }
    }
}

// ================= Physik-Punkte =================
public class Punkt
{
    public float X, Y, VX, VY, M;
    public Punkt(float x, float y, float m) { X = x; Y = y; M = m; }
    public void Kopiere(Punkt p) { X = p.X; Y = p.Y; VX = p.VX; VY = p.VY; M = p.M; }
}

public class Rad : Punkt
{
    public const float R = 13f;
    public float W, Winkel;             // Drehgeschwindigkeit (rad/s, im Uhrzeigersinn positiv) und Drehwinkel
    public bool Kontakt;
    public Rad(float x, float y) : base(x, y, 1f) { }
    public void KopiereRad(Rad r) { Kopiere(r); W = r.W; Winkel = r.Winkel; }
}

// Momentaufnahme fuer Checkpoints
public class Stand
{
    public Rad Hinten = new Rad(0, 0), Vorne = new Rad(0, 0);
    public Punkt Kopf = new Punkt(0, 0, 1);
    public int Richtung;
    public bool[] Geholt;
    public double Zeit;
}

public class Eintrag { public string Name; public double Zeit; public bool Neu; }

// ================= Spiel =================
public class Spiel
{
    public const int B = 960, H = 540, HUD = 32, LEISTE = 46;
    public const float SCHRITT = 1f / 240f, G = 1000f;
    public const float L_RF = 46f, L_RK = 48f, L_FK = 46f;

    public Strecke Strecke;
    public bool Geaendert;
    public int Modus;                   // 0 = Fahren, 1 = Bauen
    public string Ordner, Ich;
    public bool TeamOrdner;
    Raster raster = new Raster();
    List<int> kand = new List<int>();
    static readonly CultureInfo INV = CultureInfo.InvariantCulture;

    // Fahrrad und Fahrer
    public Rad Hinten, Vorne;
    public Punkt Kopf, Huefte;
    public int Richtung = 1;
    public bool Gestuerzt, Fertig, Pause, Hilfe;
    public bool Gas, Bremse, Links, Rechts, AllesAuto;
    public double Zeit, EndZeit, Rest, SturzZeit;
    public bool[] Geholt, Drin;
    float tiefste;
    Stand checkpoint;
    int checks;
    public float CamX, CamY, Zoom = 1f;
    public List<Eintrag> Bestenliste;
    public string BestenHinweis = "";
    double laufzeit, hinweisBis = 6;
    string meldung; double meldungBis;
    List<float[]> effekte = new List<float[]>();   // x, y, alter, art (0 Stern, 1 Explosion, 2 Checkpoint)

    // Editor
    public int Werkzeug;                // 0 Stift, 1 Linie, 2 Landschaft-Stift, 3 Landschaft-Linie, 4 Radierer, 5 Stern, 6 Checkpoint, 7 Boost, 8 Bombe, 9 Start
    public bool RasterAn, Verschieben, Leertaste;
    bool zeichnen;
    float ankerX, ankerY, letzterX, letzterY;
    public float MausX, MausY;          // Welt
    int mausSX, mausSY;                 // Bildschirm
    int undoBasis;
    List<Strecke> undo = new List<Strecke>(), redo = new List<Strecke>();
    public bool PanLinks, PanRechts, PanHoch, PanRunter;

    public static readonly string[] WerkzeugNamen = { "Stift", "Linie", "Landschaft-Stift", "Landschaft-Linie", "Radierer", "Stern", "Checkpoint", "Boost", "Bombe", "Start" };
    public static readonly string[] WerkzeugTasten = { "Q", "W", "A", "S", "E", "1", "2", "3", "4", "5" };

    // Schriften und Farben
    Font fHud = new Font("Segoe UI", 10f, FontStyle.Bold);
    Font fKlein = new Font("Segoe UI", 8f);
    Font fKnopf = new Font("Segoe UI", 9f, FontStyle.Bold);
    Font fMittel = new Font("Segoe UI", 18f, FontStyle.Bold);
    Font fGross = new Font("Segoe UI", 34f, FontStyle.Bold);
    Font fListe = new Font("Consolas", 11f, FontStyle.Bold);
    static readonly Color Gelb = Color.FromArgb(255, 200, 0);
    SolidBrush gelbB = new SolidBrush(Color.FromArgb(255, 200, 0));
    public List<KeyValuePair<string, Rectangle>> Knoepfe = new List<KeyValuePair<string, Rectangle>>();

    public Spiel(string status, string lokal, string ich)
    {
        Ich = string.IsNullOrEmpty(ich) ? "Spieler" : ich.Replace(";", ",");
        // gemeinsamer Ordner (falls eingetragen und erreichbar), sonst lokal
        try
        {
            if (!string.IsNullOrEmpty(status) && Directory.Exists(status))
            {
                Ordner = Path.Combine(status, "Rider");
                Directory.CreateDirectory(Ordner);
                TeamOrdner = true;
            }
        }
        catch { Ordner = null; }
        if (Ordner == null)
        {
            Ordner = string.IsNullOrEmpty(lokal) ? Path.Combine(Path.GetTempPath(), "MiniRider") : lokal;
            try { Directory.CreateDirectory(Ordner); } catch { }
        }
        LadeStrecke(Eingebaut(0));
    }

    // ================= eingebaute Strecken =================
    public static readonly string[] EingebauteNamen = { "Erste Fahrt", "Schanzenland", "Halfpipe" };

    public static Strecke Eingebaut(int nr)
    {
        Strecke s = new Strecke();
        s.Eingebaut = true;
        s.Name = EingebauteNamen[nr];
        s.Autor = "Mini Rider";
        s.StartX = 0; s.StartY = -14;
        if (nr == 0)
        {
            s.Zug(false, -300, -220, -300, 0, 400, 0);
            s.Kurve(400, 1400, 20, x => -35f * (1f - (float)Math.Cos(2 * Math.PI * (x - 400) / 500)) / 2f);
            s.Zug(false, 1400, 0, 1500, 0);
            s.Kurve(1500, 1650, 10, x => -55f * (float)Math.Pow((x - 1500) / 150f, 2));
            s.Zug(false, 1650, -55, 1655, 120, 1800, 120, 1805, -22);          // Graben unter der Schanze
            s.Kurve(1805, 2005, 10, x => -22f * (1f - (x - 1805) / 200f) * (1f - (x - 1805) / 200f));
            s.Zug(false, 2005, 0, 2200, 0);
            s.Kurve(2200, 2700, 20, x => 110f * (float)Math.Sin(Math.PI * (x - 2200) / 500));
            s.Zug(false, 2700, 0, 2800, 0);
            s.Kurve(2800, 3300, 20, x => -160f * (1f - (float)Math.Cos(Math.PI * (x - 2800) / 500)) / 2f);
            s.Zug(false, 3300, -160, 3500, -160);
            s.Kurve(3500, 3900, 20, x => -160f + 160f * (x - 3500) / 400f - 12f * (float)Math.Sin(Math.PI * (x - 3500) / 100f));
            s.Zug(false, 3900, 0, 4400, 0);
            s.Kurve(4400, 4600, 10, x => -150f * (float)Math.Pow((x - 4400) / 200f, 2));
            s.Zug(false, 4600, -150, 4600, -300);
            // Landschaft: Wolken, Baum, Ziel-Tor
            s.Zug(true, 500, -200, 540, -220, 590, -212, 620, -230, 670, -205, 640, -190, 560, -190, 500, -200);
            s.Zug(true, 2500, -260, 2550, -285, 2610, -272, 2650, -292, 2700, -262, 2600, -248, 2500, -260);
            s.Zug(true, 1100, 0, 1100, -60, 1080, -60, 1100, -95, 1120, -60, 1100, -60);
            s.Zug(true, 4250, 0, 4250, -130, 4330, -130, 4330, 0);
            s.Objekte.Add(new Objekt(0, 650, -60, 0));
            s.Objekte.Add(new Objekt(0, 1725, -110, 0));
            s.Objekte.Add(new Objekt(1, 2100, -20, 0));
            s.Objekte.Add(new Objekt(0, 2470, 58, 0));
            s.Objekte.Add(new Objekt(2, 2760, -14, 0));
            s.Objekte.Add(new Objekt(0, 3400, -190, 0));
            s.Objekte.Add(new Objekt(1, 3420, -175, 0));
            s.Objekte.Add(new Objekt(0, 4290, -25, 0));
        }
        else if (nr == 1)
        {
            s.Zug(false, -300, -250, -300, 0, 500, 0);
            // Schanze 1 mit Boost davor
            s.Kurve(500, 700, 10, x => -70f * (float)Math.Pow((x - 500) / 200f, 2));
            s.Zug(false, 700, -70, 705, 140, 990, 140, 995, -30);
            s.Kurve(995, 1295, 10, x => -30f * (1f - (x - 995) / 300f) * (1f - (x - 995) / 300f));
            s.Zug(false, 1295, 0, 1500, 0);
            // Bomben-Wiese: drueberspringen
            s.Kurve(1500, 1640, 10, x => -45f * (float)Math.Pow((x - 1500) / 140f, 2));
            s.Zug(false, 1640, -45, 1700, 0, 1950, 0);
            // steile Rampe hoch auf ein Plateau
            s.Kurve(1950, 2250, 10, x => -200f * (1f - (float)Math.Cos(Math.PI * (x - 1950) / 300)) / 2f);
            s.Zug(false, 2250, -200, 2500, -200);
            // Absprung vom Plateau ueber eine Schlucht
            s.Kurve(2500, 2620, 10, x => -200f - 40f * (float)Math.Pow((x - 2500) / 120f, 2));
            s.Zug(false, 2620, -240, 2625, 120, 2960, 120, 2965, -110);
            s.Kurve(2965, 3365, 10, x => -110f * (1f - (x - 2965) / 400f) * (1f - (x - 2965) / 400f));
            s.Zug(false, 3365, 0, 3600, 0);
            // Wellenbahn
            s.Kurve(3600, 4400, 10, x => -28f * (1f - (float)Math.Cos(2 * Math.PI * (x - 3600) / 160)) / 2f);
            s.Zug(false, 4400, 0, 4900, 0);
            s.Kurve(4900, 5100, 10, x => -150f * (float)Math.Pow((x - 4900) / 200f, 2));
            s.Zug(false, 5100, -150, 5100, -300);
            s.Zug(true, 4820, 0, 4820, -140, 4880, -140, 4880, 0);
            s.Zug(true, 850, -260, 900, -285, 960, -270, 1010, -290, 1060, -262, 960, -248, 850, -260);
            s.Objekte.Add(new Objekt(2, 380, -14, 0));
            s.Objekte.Add(new Objekt(0, 850, -170, 0));
            s.Objekte.Add(new Objekt(1, 1400, -20, 0));
            s.Objekte.Add(new Objekt(3, 1740, -10, 0));
            s.Objekte.Add(new Objekt(3, 1800, -10, 0));
            s.Objekte.Add(new Objekt(3, 1860, -10, 0));
            s.Objekte.Add(new Objekt(0, 1760, -120, 0));
            s.Objekte.Add(new Objekt(2, 1900, -14, 0));
            s.Objekte.Add(new Objekt(1, 2400, -220, 0));
            s.Objekte.Add(new Objekt(2, 2440, -214, 0));
            s.Objekte.Add(new Objekt(0, 2800, -350, 0));
            s.Objekte.Add(new Objekt(1, 3500, -20, 0));
            s.Objekte.Add(new Objekt(0, 4000, -60, 0));
            s.Objekte.Add(new Objekt(0, 4850, -25, 0));
        }
        else
        {
            // Halfpipe mit senkrechten Waenden und Plattformen oben
            s.StartX = -120; s.StartY = -14;
            s.Zug(false, -700, -500, -700, -360, -520, -360);
            s.Kurve(-520, 520, 10, x =>
            {
                float ax = Math.Abs(x);
                if (ax <= 200) return 0f;
                float t = (ax - 200) / 320f;                      // 0..1 von der Sohle bis zur Kante
                return -360f * (1f - (float)Math.Sqrt(Math.Max(0, 1 - t * t)));
            });
            s.Zug(false, 520, -360, 700, -360, 700, -500);
            s.Objekte.Add(new Objekt(0, 0, -30, 0));
            s.Objekte.Add(new Objekt(0, -490, -250, 0));
            s.Objekte.Add(new Objekt(0, 490, -250, 0));
            s.Objekte.Add(new Objekt(0, -505, -430, 0));
            s.Objekte.Add(new Objekt(0, 505, -430, 0));
            s.Objekte.Add(new Objekt(0, 610, -392, 0));
            s.Zug(true, -150, -300, -100, -325, -40, -312, 0, -332, 50, -302, -50, -290, -150, -300);
        }
        return s;
    }

    public static Strecke Leer()
    {
        Strecke s = new Strecke();
        s.Name = "Neue Strecke";
        s.Zug(false, -300, 0, 600, 0);
        return s;
    }

    public void LadeStrecke(Strecke s)
    {
        Strecke = s;
        Geaendert = false;
        undo.Clear(); redo.Clear();
        Zoom = 1f;
        Starten();
        CamX = Strecke.StartX; CamY = Strecke.StartY - 40;
    }

    public void Melde(string text) { meldung = text; meldungBis = laufzeit + 3.5; }

    public static string Dateiname(string s)
    {
        StringBuilder sb = new StringBuilder();
        foreach (char c in s.Trim()) sb.Append(char.IsLetterOrDigit(c) || c == '-' || c == ' ' ? c : '_');
        string r = sb.ToString().Trim();
        return r.Length == 0 ? "Strecke" : r;
    }

    // ================= Fahren =================
    public void Starten()
    {
        raster.Bauen(Strecke.Linien);
        int n = Strecke.Objekte.Count;
        Geholt = new bool[n]; Drin = new bool[n];
        Richtung = 1;
        Gestuerzt = Fertig = Pause = false;
        Zeit = 0; Rest = 0;
        checkpoint = null; checks = 0;
        effekte.Clear();
        Bestenliste = null; BestenHinweis = "";
        StelleRad(Strecke.StartX, Strecke.StartY);
        for (int i = 0; i < n; i++) Drin[i] = Beruehrt(Strecke.Objekte[i]);
        tiefste = Strecke.StartY;
        foreach (Seg sg in Strecke.Linien) if (!sg.Deko) tiefste = Math.Max(tiefste, Math.Max(sg.Y1, sg.Y2));
    }

    void StelleRad(float x, float y)
    {
        Hinten = new Rad(x - L_RF / 2, y);
        Vorne = new Rad(x + L_RF / 2, y);
        float kx = (L_RK * L_RK - L_FK * L_FK + L_RF * L_RF) / (2 * L_RF);
        float ky = -(float)Math.Sqrt(L_RK * L_RK - kx * kx);
        Kopf = new Punkt(Hinten.X + kx, y + ky, 1f);
        Huefte = null;
    }

    public void ZumCheckpoint()
    {
        if (Fahrschule && !Fertig && checkpoint == null) { FsNeustart(); return; }
        if (Fertig || checkpoint == null) { Starten(); return; }
        Hinten.KopiereRad(checkpoint.Hinten); Vorne.KopiereRad(checkpoint.Vorne); Kopf.Kopiere(checkpoint.Kopf);
        Richtung = checkpoint.Richtung;
        Geholt = (bool[])checkpoint.Geholt.Clone();
        Zeit = checkpoint.Zeit;
        Gestuerzt = false; Huefte = null; Pause = false;
        for (int i = 0; i < Drin.Length; i++) Drin[i] = Beruehrt(Strecke.Objekte[i]);
    }

    void SpeichereCheckpoint()
    {
        Stand s = new Stand();
        s.Hinten.KopiereRad(Hinten); s.Vorne.KopiereRad(Vorne); s.Kopf.Kopiere(Kopf);
        s.Richtung = Richtung; s.Geholt = (bool[])Geholt.Clone(); s.Zeit = Zeit;
        checkpoint = s;
        checks++;
    }

    // Fahrer dreht sich um (Z)
    public void Umdrehen()
    {
        if (Gestuerzt || Modus != 0) return;
        Rad t = Hinten; Hinten = Vorne; Vorne = t;
        Richtung = -Richtung;
        float mx = (Hinten.X + Vorne.X) / 2, my = (Hinten.Y + Vorne.Y) / 2;
        float ux = Vorne.X - Hinten.X, uy = Vorne.Y - Hinten.Y, l = (float)Math.Sqrt(ux * ux + uy * uy);
        if (l < 1) return;
        ux /= l; uy /= l;
        float d = (Kopf.X - mx) * ux + (Kopf.Y - my) * uy;
        Kopf.X -= 2 * d * ux; Kopf.Y -= 2 * d * uy;
        Kopf.VX = (Hinten.VX + Vorne.VX) / 2; Kopf.VY = (Hinten.VY + Vorne.VY) / 2;
    }

    public void Schritt(float dt)
    {
        laufzeit += dt;
        if (dt > 0.05f) dt = 0.05f;
        for (int i = effekte.Count - 1; i >= 0; i--) { effekte[i][2] += dt; if (effekte[i][2] > 0.8f) effekte.RemoveAt(i); }
        if (Fahrschule) FsPruefe(dt);
        if (Modus == 1) { SchrittEditor(dt); return; }
        if (Pause || Hilfe) return;
        Rest += dt;
        int n = 0;
        while (Rest >= SCHRITT && n < 12)
        {
            Unterschritt(SCHRITT);
            Rest -= SCHRITT; n++;
            if (!Gestuerzt && !Fertig) Zeit += SCHRITT;
        }
        PruefeObjekte();
        if (!Gestuerzt && Kopf.Y > tiefste + 1500) Sturz();       // ins Leere gefallen
        // Kamera folgt dem Rad mit etwas Vorausschau
        Punkt mitte = Gestuerzt ? Kopf : null;
        float cx = mitte != null ? mitte.X : (Hinten.X + Vorne.X + Kopf.X) / 3f;
        float cy = mitte != null ? mitte.Y : (Hinten.Y + Vorne.Y + Kopf.Y) / 3f;
        float vx = (Hinten.VX + Vorne.VX) / 2f, vy = (Hinten.VY + Vorne.VY) / 2f;
        float zx = cx + Math.Max(-160, Math.Min(160, vx * 0.18f)), zy = cy + Math.Max(-90, Math.Min(90, vy * 0.12f));
        float k = Math.Min(1f, dt * 5f);
        CamX += (zx - CamX) * k; CamY += (zy - CamY) * k;
    }

    static void Feder(Punkt a, Punkt b, float rest, float k, float c, float h)
    {
        float dx = b.X - a.X, dy = b.Y - a.Y;
        float len = (float)Math.Sqrt(dx * dx + dy * dy);
        if (len < 0.0001f) return;
        float nx = dx / len, ny = dy / len;
        float rv = (b.VX - a.VX) * nx + (b.VY - a.VY) * ny;
        float f = (k * (len - rest) + c * rv) * h;
        a.VX += f * nx / a.M; a.VY += f * ny / a.M;
        b.VX -= f * nx / b.M; b.VY -= f * ny / b.M;
    }

    void Unterschritt(float h)
    {
        Punkt[] alle = Gestuerzt ? new Punkt[] { Hinten, Vorne, Kopf, Huefte } : new Punkt[] { Hinten, Vorne, Kopf };
        foreach (Punkt p in alle) p.VY += G * h;
        Feder(Hinten, Vorne, L_RF, 9000f, 50f, h);
        bool gas = (Gas || AllesAuto) && !FsHalt;
        if (!Gestuerzt)
        {
            Feder(Hinten, Kopf, L_RK, 5000f, 35f, h);
            Feder(Vorne, Kopf, L_FK, 5000f, 35f, h);
            // Lehnen: Drehung um den Schwerpunkt (links = gegen, rechts = mit dem Uhrzeigersinn)
            float lehne = (Rechts ? 1f : 0f) - (Links ? 1f : 0f);
            if (lehne != 0)
            {
                float m = Hinten.M + Vorne.M + Kopf.M;
                float cx = (Hinten.X * Hinten.M + Vorne.X * Vorne.M + Kopf.X * Kopf.M) / m;
                float cy = (Hinten.Y * Hinten.M + Vorne.Y * Vorne.M + Kopf.Y * Kopf.M) / m;
                float drall = 0, traeg = 0;
                foreach (Punkt p in alle)
                {
                    float rx = p.X - cx, ry = p.Y - cy;
                    drall += p.M * (rx * p.VY - ry * p.VX);
                    traeg += p.M * (rx * rx + ry * ry);
                }
                float w = traeg > 0 ? drall / traeg : 0;
                if (lehne * w < 7f)
                {
                    float a = lehne * 26f * h;
                    foreach (Punkt p in alle) { p.VX += -(p.Y - cy) * a; p.VY += (p.X - cx) * a; }
                }
            }
            // Antrieb am Hinterrad
            if (gas && Richtung * Hinten.W < 70f) Hinten.W += Richtung * 300f * h;
            if (Bremse || FsHalt) { Bremsen(Hinten, h); Bremsen(Vorne, h); }
        }
        else Feder(Kopf, Huefte, 22f, 3000f, 20f, h);
        Hinten.W *= 1f - 0.15f * h;
        Vorne.W *= 1f - 0.15f * h;
        foreach (Punkt p in alle)
        {
            float v2 = p.VX * p.VX + p.VY * p.VY;
            if (v2 > 2400f * 2400f) { float f = 2400f / (float)Math.Sqrt(v2); p.VX *= f; p.VY *= f; }
            p.X += p.VX * h; p.Y += p.VY * h;
        }
        Hinten.Winkel += Hinten.W * h;
        Vorne.Winkel += Vorne.W * h;
        RadStoss(Hinten);
        RadStoss(Vorne);
        if (!Gestuerzt)
        {
            if (Abstand(Kopf.X, Kopf.Y, 7f) || Umgekippt()) Sturz();
        }
        else { BallStoss(Kopf, 7f); BallStoss(Huefte, 5f); }
    }

    static void Bremsen(Rad r, float h)
    {
        if (r.W > 0) r.W = Math.Max(0, r.W - 400f * h);
        else r.W = Math.Min(0, r.W + 400f * h);
    }

    static void Naechster(Seg s, float x, float y, out float qx, out float qy)
    {
        float dx = s.X2 - s.X1, dy = s.Y2 - s.Y1;
        float l2 = dx * dx + dy * dy;
        float t = l2 > 0 ? ((x - s.X1) * dx + (y - s.Y1) * dy) / l2 : 0;
        if (t < 0) t = 0; else if (t > 1) t = 1;
        qx = s.X1 + dx * t; qy = s.Y1 + dy * t;
    }

    // Rad gegen Linien: herausschieben, abfedern und Reibung mit Raddrehung
    void RadStoss(Rad w)
    {
        w.Kontakt = false;
        raster.Abfrage(w.X, w.Y, Rad.R + 2, kand);
        foreach (int i in kand)
        {
            float qx, qy;
            Naechster(Strecke.Linien[i], w.X, w.Y, out qx, out qy);
            float dx = w.X - qx, dy = w.Y - qy, d2 = dx * dx + dy * dy;
            if (d2 >= Rad.R * Rad.R || d2 < 1e-8f) continue;
            float d = (float)Math.Sqrt(d2), nx = dx / d, ny = dy / d;
            w.X += nx * (Rad.R - d); w.Y += ny * (Rad.R - d);
            float vn = w.VX * nx + w.VY * ny;
            float jn = 0;
            if (vn < 0) { jn = -vn * 1.08f; w.VX += nx * jn; w.VY += ny * jn; }
            float tx = -ny, ty = nx;
            float rutsch = w.VX * tx + w.VY * ty - w.W * Rad.R;
            float jt = -rutsch / 3f;
            float max = 2.0f * jn;
            if (jt > max) jt = max; else if (jt < -max) jt = -max;
            w.VX += tx * jt; w.VY += ty * jt;
            w.W -= 2f * jt / Rad.R;
            w.Kontakt = true;
        }
    }

    void BallStoss(Punkt p, float rad)
    {
        raster.Abfrage(p.X, p.Y, rad + 2, kand);
        foreach (int i in kand)
        {
            float qx, qy;
            Naechster(Strecke.Linien[i], p.X, p.Y, out qx, out qy);
            float dx = p.X - qx, dy = p.Y - qy, d2 = dx * dx + dy * dy;
            if (d2 >= rad * rad || d2 < 1e-8f) continue;
            float d = (float)Math.Sqrt(d2), nx = dx / d, ny = dy / d;
            p.X += nx * (rad - d); p.Y += ny * (rad - d);
            float vn = p.VX * nx + p.VY * ny;
            if (vn < 0) { p.VX -= nx * vn * 1.3f; p.VY -= ny * vn * 1.3f; }
            float tx = -ny, ty = nx, vt = p.VX * tx + p.VY * ty;
            p.VX -= tx * vt * 0.08f; p.VY -= ty * vt * 0.08f;
        }
    }

    bool Abstand(float x, float y, float rad)
    {
        raster.Abfrage(x, y, rad + 1, kand);
        foreach (int i in kand)
        {
            float qx, qy;
            Naechster(Strecke.Linien[i], x, y, out qx, out qy);
            if ((x - qx) * (x - qx) + (y - qy) * (y - qy) < rad * rad) return true;
        }
        return false;
    }

    // Kopf unter dem Rahmen = ueberschlagen
    bool Umgekippt()
    {
        float ux = Vorne.X - Hinten.X, uy = Vorne.Y - Hinten.Y;
        float kx = Kopf.X - Hinten.X, ky = Kopf.Y - Hinten.Y;
        return (ux * ky - uy * kx) * -Richtung < 0;
    }

    void Sturz()
    {
        if (Gestuerzt) return;
        Gestuerzt = true;
        SturzZeit = laufzeit;
        PointF sitz = Lokal(12, 26);
        Huefte = new Punkt(sitz.X, sitz.Y, 0.8f);
        Huefte.VX = (Hinten.VX + Vorne.VX) / 2; Huefte.VY = (Hinten.VY + Vorne.VY) / 2;
    }

    bool Beruehrt(Objekt o)
    {
        float r = o.Art == 1 ? 16f : 12f;
        return Nah(Hinten, o, r + Rad.R) || Nah(Vorne, o, r + Rad.R) || Nah(Kopf, o, r + 7);
    }

    static bool Nah(Punkt p, Objekt o, float r) { float dx = p.X - o.X, dy = p.Y - o.Y; return dx * dx + dy * dy < r * r; }

    void PruefeObjekte()
    {
        for (int i = 0; i < Strecke.Objekte.Count; i++)
        {
            Objekt o = Strecke.Objekte[i];
            bool trifft = Beruehrt(o);
            if (o.Art == 0 && trifft && !Geholt[i] && !Gestuerzt && !Fertig)
            {
                Geholt[i] = true;
                effekte.Add(new float[] { o.X, o.Y, 0, 0 });
                if (Gesammelt() == Strecke.Sterne) Ziel();
            }
            else if (o.Art == 1 && trifft && !Geholt[i] && !Gestuerzt && !Fertig)
            {
                Geholt[i] = true;
                SpeichereCheckpoint();
                effekte.Add(new float[] { o.X, o.Y, 0, 2 });
                Melde("Checkpoint " + checks + " erreicht");
            }
            else if (o.Art == 2 && trifft && !Drin[i])
            {
                float bx = (float)Math.Cos(o.W) * 520f, by = (float)Math.Sin(o.W) * 520f;
                foreach (Punkt p in new Punkt[] { Hinten, Vorne, Kopf, Huefte }) if (p != null) { p.VX += bx; p.VY += by; }
            }
            else if (o.Art == 3 && trifft && !Gestuerzt)
            {
                Sturz();
                effekte.Add(new float[] { o.X, o.Y, 0, 1 });
                foreach (Punkt p in new Punkt[] { Hinten, Vorne, Kopf, Huefte })
                {
                    float dx = p.X - o.X, dy = p.Y - o.Y, d = Math.Max(5f, (float)Math.Sqrt(dx * dx + dy * dy));
                    p.VX += dx / d * 650f; p.VY += dy / d * 650f - 250f;
                }
            }
            Drin[i] = trifft;
        }
    }

    public int Gesammelt()
    {
        int n = 0;
        for (int i = 0; i < Strecke.Objekte.Count && i < Geholt.Length; i++) if (Strecke.Objekte[i].Art == 0 && Geholt[i]) n++;
        return n;
    }

    void Ziel()
    {
        Fertig = true;
        EndZeit = Zeit;
        if (Fahrschule) { BestenHinweis = ""; Bestenliste = new List<Eintrag>(); return; }   // Uebung: keine Bestenliste
        if (Geaendert) { BestenHinweis = "Strecke ge\u00e4ndert \u2013 erst speichern, dann z\u00e4hlt die Zeit"; return; }
        BestenHinweis = "Bestenliste wird geladen ...";
        string datei = ZeitenDatei();
        double zeit = EndZeit;
        string ich = Ich;
        ThreadPool.QueueUserWorkItem(delegate
        {
            List<Eintrag> l = new List<Eintrag>();
            string hinweis = "";
            try
            {
                for (int v = 0; v < 4; v++)
                {
                    try
                    {
                        using (FileStream fs = new FileStream(datei, FileMode.Append, FileAccess.Write, FileShare.Read))
                        using (StreamWriter sw = new StreamWriter(fs, new UTF8Encoding(false)))
                            sw.WriteLine(ich + ";" + zeit.ToString("0.000", INV) + ";" + DateTime.Now.ToString("yyyy-MM-dd HH:mm", INV));
                        break;
                    }
                    catch (IOException) { Thread.Sleep(300); }
                }
                Dictionary<string, double> beste = new Dictionary<string, double>();
                foreach (string z in File.ReadAllLines(datei, Encoding.UTF8))
                {
                    string[] p = z.Split(';');
                    double t;
                    if (p.Length < 2 || !double.TryParse(p[1], NumberStyles.Float, INV, out t)) continue;
                    if (!beste.ContainsKey(p[0]) || t < beste[p[0]]) beste[p[0]] = t;
                }
                foreach (KeyValuePair<string, double> kv in beste)
                {
                    Eintrag e = new Eintrag(); e.Name = kv.Key; e.Zeit = kv.Value;
                    e.Neu = kv.Key == ich && Math.Abs(kv.Value - zeit) < 0.0005;
                    l.Add(e);
                }
                l.Sort((a, b) => a.Zeit.CompareTo(b.Zeit));
            }
            catch (Exception ex) { hinweis = "Bestenliste nicht erreichbar: " + ex.Message; }
            Bestenliste = l;
            BestenHinweis = hinweis;
        });
    }

    string ZeitenDatei()
    {
        if (Strecke.Datei != null && !Strecke.Eingebaut) return Path.ChangeExtension(Strecke.Datei, ".zeiten");
        return Path.Combine(Ordner, "eingebaut_" + Dateiname(Strecke.Name) + ".zeiten");
    }

    // ================= Editor =================
    public void Modus_Wechseln()
    {
        zeichnen = false; Verschieben = false;
        if (Modus == 0)
        {
            Modus = 1;
            Gas = Bremse = Links = Rechts = false;
        }
        else
        {
            Modus = 0;
            Starten();
            CamX = Strecke.StartX; CamY = Strecke.StartY - 40;
            hinweisBis = laufzeit + 5;
            if (Fahrschule && FsNr >= 1 && FsNr <= 8) FsSetze(FsStart[FsNr]);   // Fahr-Schritt: an seinen Anfang
        }
    }

    public void SetzeModus(int m) { if (Modus != m) Modus_Wechseln(); }

    void SchrittEditor(float dt)
    {
        float v = 600f / Zoom * dt;
        if (PanLinks) CamX -= v;
        if (PanRechts) CamX += v;
        if (PanHoch) CamY -= v;
        if (PanRunter) CamY += v;
    }

    public float WeltX(int sx) { return (sx - B / 2f) / Zoom + CamX; }
    public float WeltY(int sy) { return (sy - (HUD + H) / 2f) / Zoom + CamY; }
    float SX(float x) { return (x - CamX) * Zoom + B / 2f; }
    float SY(float y) { return (y - CamY) * Zoom + (HUD + H) / 2f; }
    PointF S(float x, float y) { return new PointF(SX(x), SY(y)); }

    public void Merke()
    {
        undo.Add(Strecke.Kopie());
        if (undo.Count > 60) undo.RemoveAt(0);
        redo.Clear();
    }

    public void Rueckgaengig()
    {
        if (undo.Count == 0) return;
        redo.Add(Strecke.Kopie());
        Strecke = undo[undo.Count - 1];
        undo.RemoveAt(undo.Count - 1);
        Geaendert = true;
    }

    public void Wiederholen()
    {
        if (redo.Count == 0) return;
        undo.Add(Strecke.Kopie());
        Strecke = redo[redo.Count - 1];
        redo.RemoveAt(redo.Count - 1);
        Geaendert = true;
    }

    public void Leeren()
    {
        Merke();
        Strecke.Linien.Clear();
        Strecke.Objekte.Clear();
        Geaendert = true;
    }

    // Punkt an Raster und vorhandene Linienenden anhaengen
    void Fang(ref float x, ref float y)
    {
        if (RasterAn) { x = (float)Math.Round(x / 10f) * 10f; y = (float)Math.Round(y / 10f) * 10f; }
        float best = 10f / Zoom, bx = x, by = y;
        best *= best;
        foreach (Seg s in Strecke.Linien)
        {
            float d1 = (s.X1 - x) * (s.X1 - x) + (s.Y1 - y) * (s.Y1 - y);
            if (d1 < best) { best = d1; bx = s.X1; by = s.Y1; }
            float d2 = (s.X2 - x) * (s.X2 - x) + (s.Y2 - y) * (s.Y2 - y);
            if (d2 < best) { best = d2; bx = s.X2; by = s.Y2; }
        }
        x = bx; y = by;
    }

    public void MausRunter(int sx, int sy, bool rechts)
    {
        mausSX = sx; mausSY = sy;
        float x = WeltX(sx), y = WeltY(sy);
        if (rechts || Leertaste) { Verschieben = true; return; }
        undoBasis = undo.Count;
        switch (Werkzeug)
        {
            case 0: case 2: case 1: case 3:
                Merke();
                Fang(ref x, ref y);
                ankerX = letzterX = x; ankerY = letzterY = y;
                zeichnen = true;
                break;
            case 4:
                Merke();
                zeichnen = true;
                if (!Radiere(x, y)) { }
                break;
            case 5: case 6: case 8:
                Merke();
                if (RasterAn) { x = (float)Math.Round(x / 10f) * 10f; y = (float)Math.Round(y / 10f) * 10f; }
                Strecke.Objekte.Add(new Objekt(Werkzeug == 5 ? 0 : Werkzeug == 6 ? 1 : 3, x, y, 0));
                Geaendert = true;
                break;
            case 7:
                Merke();
                ankerX = x; ankerY = y; zeichnen = true;
                break;
            case 9:
                Merke();
                Strecke.StartX = x; Strecke.StartY = y;
                Geaendert = true;
                break;
        }
    }

    public void MausBewegt(int sx, int sy)
    {
        float x = WeltX(sx), y = WeltY(sy);
        if (Verschieben)
        {
            CamX -= (sx - mausSX) / Zoom; CamY -= (sy - mausSY) / Zoom;
            mausSX = sx; mausSY = sy;
            MausX = WeltX(sx); MausY = WeltY(sy);
            return;
        }
        mausSX = sx; mausSY = sy;
        MausX = x; MausY = y;
        if (!zeichnen) return;
        if (Werkzeug == 0 || Werkzeug == 2)
        {
            if (RasterAn) { x = (float)Math.Round(x / 10f) * 10f; y = (float)Math.Round(y / 10f) * 10f; }
            float dx = x - letzterX, dy = y - letzterY;
            if (dx * dx + dy * dy >= Math.Max(16f, 64f / (Zoom * Zoom)))
            {
                Strecke.Linien.Add(new Seg(letzterX, letzterY, x, y, Werkzeug == 2));
                letzterX = x; letzterY = y;
                Geaendert = true;
            }
        }
        else if (Werkzeug == 4) Radiere(x, y);
    }

    public void MausHoch(int sx, int sy)
    {
        if (Verschieben) { Verschieben = false; return; }
        if (!zeichnen) return;
        zeichnen = false;
        float x = WeltX(sx), y = WeltY(sy);
        if (Werkzeug == 0 || Werkzeug == 2)
        {
            Fang(ref x, ref y);
            float dx = x - letzterX, dy = y - letzterY;
            if (dx * dx + dy * dy > 4f) { Strecke.Linien.Add(new Seg(letzterX, letzterY, x, y, Werkzeug == 2)); Geaendert = true; }
        }
        else if (Werkzeug == 1 || Werkzeug == 3)
        {
            Fang(ref x, ref y);
            float dx = x - ankerX, dy = y - ankerY;
            if (dx * dx + dy * dy > 4f) { Strecke.Linien.Add(new Seg(ankerX, ankerY, x, y, Werkzeug == 3)); Geaendert = true; }
        }
        else if (Werkzeug == 7)
        {
            float dx = x - ankerX, dy = y - ankerY;
            float w = dx * dx + dy * dy > 64f / (Zoom * Zoom) ? (float)Math.Atan2(dy, dx) : 0f;
            Strecke.Objekte.Add(new Objekt(2, ankerX, ankerY, w));
            Geaendert = true;
        }
        // nichts veraendert (z. B. Radierer ins Leere): Rueckgaengig-Schritt wieder entfernen
        if (undo.Count > undoBasis && !GleicheStrecke(undo[undo.Count - 1], Strecke)) return;
        if (undo.Count > undoBasis) undo.RemoveAt(undo.Count - 1);
    }

    static bool GleicheStrecke(Strecke a, Strecke b)
    {
        return a.Linien.Count == b.Linien.Count && a.Objekte.Count == b.Objekte.Count && a.StartX == b.StartX && a.StartY == b.StartY;
    }

    bool Radiere(float x, float y)
    {
        float r = 12f / Zoom;
        int vorher = Strecke.Linien.Count + Strecke.Objekte.Count;
        Strecke.Linien.RemoveAll(s =>
        {
            float qx, qy;
            Naechster(s, x, y, out qx, out qy);
            return (qx - x) * (qx - x) + (qy - y) * (qy - y) < r * r;
        });
        float ro = r + 12f;
        Strecke.Objekte.RemoveAll(o => (o.X - x) * (o.X - x) + (o.Y - y) * (o.Y - y) < ro * ro);
        bool weg = Strecke.Linien.Count + Strecke.Objekte.Count < vorher;
        if (weg) Geaendert = true;
        return weg;
    }

    public void Zoomen(int sx, int sy, float faktor)
    {
        float wx = WeltX(sx), wy = WeltY(sy);
        Zoom = Math.Max(0.2f, Math.Min(3f, Zoom * faktor));
        CamX = wx - (sx - B / 2f) / Zoom;
        CamY = wy - (sy - (HUD + H) / 2f) / Zoom;
    }

    // Werkzeugleiste links im Bau-Modus
    public static Rectangle WerkzeugFeld(int i)
    {
        int y = HUD + 10 + i * 38 + (i >= 5 ? 8 : 0);
        return new Rectangle(8, y, 34, 34);
    }

    public int WerkzeugBei(int x, int y)
    {
        for (int i = 0; i < 10; i++) if (WerkzeugFeld(i).Contains(x, y)) return i;
        return -1;
    }

    // ================= Fahrschule (gefuehrtes Tutorial) =================
    // Eigene Uebungsstrecke: erst Fahren (Gas, Bremsen, Schanze, Umdrehen, Sterne, Checkpoint, Boost, Bomben),
    // dann Bauen (Linie, Stern, Ansicht, Startpunkt, Probefahrt). Nichts wird gespeichert, keine Bestenliste.
    public bool Fahrschule;
    public int FsNr;
    Strecke fsVorher;
    bool fsVorherGeaendert;
    int fsVorherModus;
    List<Strecke> fsUndo, fsRedo;
    double fsZeit, fsGeschafft = -1;
    float fsUmdrehX = float.NaN, fsBasisX, fsBasisY, fsBasisZoom, fsZone = 700;   // fsZone: Anfang des Haltefelds
    int fsBasisLinien, fsBasisSterne;
    public RectangleF FsKarte;
    RectangleF[] fsKnopf = new RectangleF[3];   // Zurueck, Beenden, Weiter
    public Rectangle HilfeFahrschule;            // Knopf in der Hilfe-Tafel
    Font fsTitelF = new Font("Segoe UI", 13f, FontStyle.Bold);
    Font fsTextF = new Font("Segoe UI", 9.5f);

    // Uebungsstrecke: Schanze bei 1300, Huegel bei 3000, Absprung ueber die Bomben bei 4100
    public const int FS_STERN1 = 0, FS_STERN2 = 1, FS_CHECK = 2, FS_STERN3 = 7;
    static readonly float[] FsStart = { 0, 0, 400, 950, 2000, 2300, 3400, 3950, 4750 };   // Startpunkt der Fahr-Schritte
    // Modus, den ein Schritt braucht: 0 = Fahren, 1 = Bauen, -1 = egal
    static readonly int[] FsModus = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, -1, -1 };

    public static readonly string[] FsTitel = {
        "WILLKOMMEN IN DER FAHRSCHULE", "GAS GEBEN", "BREMSEN", "LEHNEN UND SPRINGEN", "UMDREHEN", "STERNE SAMMELN",
        "CHECKPOINT", "BOOST UND BOMBEN", "ZIEL", "BAU-MODUS", "LINIEN ZEICHNEN", "OBJEKTE SETZEN", "ANSICHT BEWEGEN",
        "STARTPUNKT", "PROBEFAHRT", "SPEICHERN UND TEILEN", "BESTANDEN!" };
    public static readonly string[] FsText = {
        "Erst lernst du Fahren, danach baust du eine eigene Strecke. Du f\u00e4hrst auf einer \u00dcbungsstrecke \u2013 nichts wird gespeichert, keine Bestenliste. Weiter geht es mit Enter oder dem Knopf unten rechts.",
        "Halte \u2191 oder W gedr\u00fcckt: Das Hinterrad treibt an.",
        "Mit \u2193 oder S bremst du. Rollst du zu weit, startet R den Schritt neu.",
        "Mit \u2190 oder A lehnst du dich nach hinten, mit \u2192 oder D nach vorn. So h\u00e4ltst du das Rad auf Rampen und in der Luft gerade \u2013 lande m\u00f6glichst auf beiden R\u00e4dern.",
        "Mit Z drehst du dich um und f\u00e4hrst in die andere Richtung. Praktisch, wenn du einen Stern verpasst hast.",
        "Sterne sind das Ziel jeder Strecke: Wer alle eingesammelt hat, ist fertig. Dreh dich wieder um (Z) und hol die zwei Sterne \u2013 einer liegt auf dem H\u00fcgel.",
        "Die blaue Fahne ist ein Checkpoint. F\u00e4hrst du hindurch, merkt sich das Spiel die Stelle samt Zeit und Sternen.",
        "Der gelbe Kreis ist ein Boost und schiebt dich in seine Richtung. Rote Bomben werfen dich vom Rad. St\u00fcrzt du, bringt dich Enter zum Checkpoint zur\u00fcck.",
        "Jetzt nur noch der letzte Stern \u2013 verpasst du ihn, dreh mit Z um. Sind alle Sterne gesammelt, bleibt die Uhr stehen \u2013 auf echten Strecken kommst du dann in die Bestenliste.",
        "Im Bau-Modus zeichnest du eigene Strecken. Du wechselst mit Tab oder dem Knopf \u201eBauen\u201c oben.",
        "Links ist die Werkzeugleiste. W\u00e4hle die Linie (Taste W) oder den Stift (Q) und zieh mit gedr\u00fcckter linker Maustaste. Schwarze Linien sind fahrbar, graue Landschaft (A, S) ist nur Deko.",
        "Mit 1 bis 4 setzt du Stern, Checkpoint, Boost und Bombe. Beim Boost klickst du und ziehst in die Richtung, in die er schieben soll.",
        "Mit der rechten Maustaste oder Leertaste + Ziehen verschiebst du die Ansicht, das Mausrad zoomt. Auch die Pfeiltasten schieben.",
        "Mit 5 (Start) legst du fest, wo das Rad losf\u00e4hrt. Fehler? Strg+Z macht r\u00fcckg\u00e4ngig, E ist der Radierer.",
        "Mit Tab f\u00e4hrst du deine Strecke sofort Probe \u2013 ab dem Startpunkt.",
        "\u201eSpeichern\u201c legt eine Strecke im gemeinsamen Ordner ab, unter \u201eStrecken\u201c finden sie alle Kollegen. Jede Strecke hat ihre eigene Bestenliste. Die \u00dcbungsstrecke hier wird nicht gespeichert.",
        "Gl\u00fcckwunsch, du hast die Fahrschule bestanden! Mit Enter geht es zur\u00fcck zu deiner Strecke. Die Fahrschule findest du jederzeit wieder mit F2, unter \u201eStrecken\u201c oder in der Hilfe (?)." };
    // Schritt 16 ohne gemeinsamen Ordner
    static readonly string FsTextLokal = "\u201eSpeichern\u201c legt eine Strecke auf diesem PC ab, unter \u201eStrecken\u201c findest du sie wieder. Tr\u00e4gst du oben in der .bat einen gemeinsamen Ordner ein, sehen dort alle Kollegen deine Strecken. Jede Strecke hat ihre eigene Bestenliste. Die \u00dcbungsstrecke hier wird nicht gespeichert.";
    public static readonly string[] FsAufgabe = {
        null, "Fahre bis zur gelben Fahne.", "Halte im gelben Feld an.", "Spring \u00fcber den Graben und fahre bis zur Fahne.",
        "Dreh dich um (Z) und fahre zur\u00fcck bis zur Fahne.", "Sammle die zwei Sterne.", "Fahre durch den Checkpoint.",
        "Spring \u00fcber die Bomben bis zur Fahne.", "Sammle den letzten Stern.", "Wechsle in den Bau-Modus (Tab).",
        "Zeichne eine Linie.", "Setze einen Stern (Taste 1, dann klicken).", "Verschiebe oder zoome die Ansicht.",
        "Setze den Startpunkt neu (Taste 5, dann klicken).", "Wechsle zum Fahren (Tab).", null, null };
    static readonly string[] FsLob = {
        "", "Los geht's!", "Punktlandung!", "Sauber gelandet!", "Gut gewendet!", "Beide Sterne!", "Checkpoint gespeichert!",
        "\u00dcber die Bomben!", "Alle Sterne \u2013 Ziel!", "Willkommen in der Werkstatt!", "Sch\u00f6ne Linie!", "Stern gesetzt!",
        "Alles im Blick!", "Startpunkt sitzt!", "Viel Spa\u00df bei der Probefahrt!", "", "" };

    public static Strecke FsBahn()
    {
        Strecke s = new Strecke();
        s.Eingebaut = true;
        s.Name = "Fahrschule";
        s.Autor = "Mini Rider";
        s.StartX = 0; s.StartY = -14;
        s.Zug(false, -300, -220, -300, 0, 1300, 0);
        // Schanze ueber einen Graben
        s.Kurve(1300, 1450, 10, x => -55f * (float)Math.Pow((x - 1300) / 150f, 2));
        s.Zug(false, 1450, -55, 1455, 120, 1600, 120, 1605, -22);
        s.Kurve(1605, 1805, 10, x => -22f * (1f - (x - 1605) / 200f) * (1f - (x - 1605) / 200f));
        s.Zug(false, 1805, 0, 3000, 0);
        // Huegel mit Stern
        s.Kurve(3000, 3300, 10, x => -70f * (float)Math.Sin(Math.PI * (x - 3000) / 300));
        s.Zug(false, 3300, 0, 4100, 0);
        // Absprung ueber die Bomben
        s.Kurve(4100, 4240, 10, x => -45f * (float)Math.Pow((x - 4100) / 140f, 2));
        s.Zug(false, 4240, -45, 4300, 0, 5400, 0, 5400, -300);
        // Landschaft: Baum, Ziel-Tor, Wolken
        s.Zug(true, 2300, 0, 2300, -60, 2280, -60, 2300, -95, 2320, -60, 2300, -60);
        s.Zug(true, 5120, 0, 5120, -130, 5200, -130, 5200, 0);
        s.Zug(true, 500, -200, 540, -220, 590, -212, 620, -230, 670, -205, 640, -190, 560, -190, 500, -200);
        s.Zug(true, 3500, -260, 3550, -285, 3610, -272, 3650, -292, 3700, -262, 3600, -248, 3500, -260);
        s.Objekte.Add(new Objekt(0, 2600, -25, 0));     // Stern
        s.Objekte.Add(new Objekt(0, 3150, -100, 0));    // Stern auf dem Huegel
        s.Objekte.Add(new Objekt(1, 3900, -20, 0));     // Checkpoint
        s.Objekte.Add(new Objekt(2, 4000, -14, 0));     // Boost
        s.Objekte.Add(new Objekt(3, 4340, -10, 0));     // Bomben
        s.Objekte.Add(new Objekt(3, 4400, -10, 0));
        s.Objekte.Add(new Objekt(3, 4460, -10, 0));
        s.Objekte.Add(new Objekt(0, 5000, -25, 0));     // letzter Stern
        return s;
    }

    public void StarteFahrschule()
    {
        if (Fahrschule) return;
        fsVorher = Strecke; fsVorherGeaendert = Geaendert; fsVorherModus = Modus;
        fsUndo = undo; fsRedo = redo;
        undo = new List<Strecke>(); redo = new List<Strecke>();
        zeichnen = false; Verschieben = false; Hilfe = false;
        Gas = Bremse = Links = Rechts = false;
        Modus = 0;
        Fahrschule = true;
        LadeStrecke(FsBahn());
        ZeigeSchritt(0);
    }

    // zurueck zur vorherigen Strecke, mit allen ungespeicherten Aenderungen
    public void BeendeFahrschule()
    {
        if (!Fahrschule) return;
        Fahrschule = false;
        zeichnen = false; Verschieben = false;
        Modus = 0;
        LadeStrecke(fsVorher);
        Geaendert = fsVorherGeaendert;
        undo = fsUndo; redo = fsRedo;
        if (fsVorherModus == 1) Modus_Wechseln();
        Melde("Fahrschule beendet");
    }

    public void ZeigeSchritt(int n) { ZeigeSchritt(n, false); }

    // springen = per Zurueck oder R gewaehlt: Rad an den Anfang des Schritts setzen
    void ZeigeSchritt(int n, bool springen)
    {
        if (!Fahrschule) return;
        if (n < 0) n = 0;
        if (n >= FsTitel.Length) { BeendeFahrschule(); return; }
        FsNr = n;
        fsGeschafft = -1;
        if (FsModus[n] >= 0 && Modus != FsModus[n]) Modus_Wechseln();
        if (springen && n >= 1 && n <= 8) FsSetze(FsStart[n]);
        fsUmdrehX = float.NaN;
        fsBasisLinien = 0;
        foreach (Seg sg in Strecke.Linien) if (!sg.Deko) fsBasisLinien++;
        fsBasisSterne = Strecke.Sterne;
        fsBasisX = CamX; fsBasisY = CamY; fsBasisZoom = Zoom;
        fsStartAlt = new PointF(Strecke.StartX, Strecke.StartY);
        if (n == 2 && Modus == 0)
        {
            // Haltefeld ein Stueck vor dem Rad, aber vor der Schanze
            fsZone = Math.Max(650, FsMitteX() + 250);
            if (fsZone > 1000) { FsSetze(FsStart[2]); fsZone = 650; }
        }
        hinweisBis = 0;
    }

    public void FsWeiter()
    {
        // Aufgabe uebersprungen: Rad hinter die Stelle setzen, an der es haengt
        bool ueber = fsGeschafft < 0 && FsAufgabe[FsNr] != null;
        int n = FsNr + 1;
        ZeigeSchritt(n);
        if (ueber && n >= 2 && n <= 8 && Modus == 0 && (Hinten.X + Vorne.X) / 2 < FsStart[n] - 50) FsSetze(FsStart[n]);
    }

    public void FsZurueck() { ZeigeSchritt(FsNr - 1, true); }

    // R in der Fahrschule: den aktuellen Fahr-Schritt neu beginnen
    public void FsNeustart()
    {
        if (FsNr >= 1 && FsNr <= 8) ZeigeSchritt(FsNr, true);
        else Starten();
    }

    // Rad an eine Stelle der Uebungsstrecke setzen; alles dahinter wird wieder eingesammelt
    void FsSetze(float x)
    {
        Gestuerzt = Fertig = Pause = false;
        Richtung = 1;
        StelleRad(x, -14);
        for (int i = 0; i < Strecke.Objekte.Count && i < Geholt.Length; i++)
            if (Strecke.Objekte[i].X >= x - 30) Geholt[i] = false;
        if (checkpoint != null && !FsGeholt(FS_CHECK)) { checkpoint = null; checks = 0; }
        for (int i = 0; i < Drin.Length; i++) Drin[i] = Beruehrt(Strecke.Objekte[i]);
        CamX = x; CamY = -54;
    }

    // Enter: im Info-Schritt weiter, sonst wie immer zum Checkpoint
    public void FsEnter()
    {
        if (FsAufgabe[FsNr] == null) FsWeiter();
        else if (Modus == 0) ZumCheckpoint();
    }

    public bool FsKlick(int x, int y)
    {
        if (!Fahrschule || !FsKarte.Contains(x, y)) return false;
        if (FsNr > 0 && fsKnopf[0].Contains(x, y)) FsZurueck();
        else if (fsKnopf[1].Contains(x, y)) BeendeFahrschule();
        else if (fsKnopf[2].Contains(x, y)) FsWeiter();
        return true;                    // Klick auf die Karte zeichnet nichts
    }

    float FsMitteX() { return (Hinten.X + Vorne.X) / 2; }

    void FsPruefe(float dt)
    {
        fsZeit += dt;
        if (fsGeschafft >= 0)
        {
            if (fsZeit - fsGeschafft > (FsNr == 1 ? 0.7 : 1.8)) FsWeiter();
            return;
        }
        float mx = FsMitteX();
        float vx = (Hinten.VX + Vorne.VX) / 2;
        bool ok = false;
        bool faehrt = Modus == 0 && !Gestuerzt;
        switch (FsNr)
        {
            case 1: ok = faehrt && mx >= 450; break;
            case 2: ok = faehrt && mx >= fsZone && mx <= fsZone + 200 && Math.Abs(vx) < 15 && Hinten.Kontakt && Vorne.Kontakt; break;
            case 3: ok = faehrt && mx >= 1900 && (Hinten.Kontakt || Vorne.Kontakt); break;
            case 4:
                if (Richtung == -1 && float.IsNaN(fsUmdrehX)) fsUmdrehX = mx;
                if (Richtung == 1) fsUmdrehX = float.NaN;
                ok = faehrt && Richtung == -1 && mx <= fsUmdrehX - 100;
                break;
            case 5: ok = Modus == 0 && FsGeholt(FS_STERN1) && FsGeholt(FS_STERN2); break;
            case 6: ok = Modus == 0 && FsGeholt(FS_CHECK); break;
            case 7: ok = faehrt && mx >= 4700 && (Hinten.Kontakt || Vorne.Kontakt); break;
            case 8: ok = Modus == 0 && FsGeholt(FS_STERN3); break;
            case 9: ok = Modus == 1; break;
            case 10:
                int n = 0;
                foreach (Seg sg in Strecke.Linien) if (!sg.Deko) n++;
                ok = n > fsBasisLinien && !zeichnen;
                break;
            case 11: ok = Strecke.Sterne > fsBasisSterne; break;
            case 12: ok = !Verschieben && (Math.Abs(CamX - fsBasisX) + Math.Abs(CamY - fsBasisY) > 150 || Math.Abs(Zoom - fsBasisZoom) > 0.12f); break;
            case 13: ok = Strecke.StartX != fsStartAlt.X || Strecke.StartY != fsStartAlt.Y; break;
            case 14: ok = Modus == 0; break;
        }
        if (ok) fsGeschafft = fsZeit;
    }
    PointF fsStartAlt;
    public float FsHaltefeld { get { return fsZone; } }
    // nach einer geschafften Fahr-Aufgabe haelt das Rad kurz an, damit man die naechste Karte lesen kann
    bool FsHalt { get { return Fahrschule && fsGeschafft >= 0 && FsNr >= 1 && FsNr <= 8 && Modus == 0; } }

    // Rahmen um Knoepfe und Werkzeuge
    RectangleF FsRahmen()
    {
        switch (FsNr)
        {
            case 9: return KnopfFeld("bauen");
            case 10: return RectangleF.Union(WerkzeugFeld(0), WerkzeugFeld(1));
            case 11: return RectangleF.Union(WerkzeugFeld(5), WerkzeugFeld(8));
            case 13: return WerkzeugFeld(9);
            case 14: return KnopfFeld("fahren");
            case 15: return RectangleF.Union(KnopfFeld("strecken"), KnopfFeld("speichern"));
        }
        return RectangleF.Empty;
    }

    RectangleF KnopfFeld(string id)
    {
        foreach (KeyValuePair<string, Rectangle> k in Knoepfe) if (k.Key == id) return k.Value;
        return RectangleF.Empty;
    }

    void FsFahne(Graphics g, float wx, float wy, bool puls)
    {
        float x = SX(wx), y = SY(wy), hoch = 70 * Zoom;
        using (Pen p = new Pen(Color.FromArgb(60, 60, 66), Math.Max(1.5f, 2.5f * Zoom))) g.DrawLine(p, x, y, x, y - hoch);
        PointF[] f = { new PointF(x, y - hoch), new PointF(x + 30 * Zoom, y - hoch + 9 * Zoom), new PointF(x, y - hoch + 18 * Zoom) };
        using (SolidBrush b = new SolidBrush(puls ? Gelb : Color.FromArgb(255, 226, 110))) g.FillPolygon(b, f);
        using (Pen p = new Pen(Color.FromArgb(150, 110, 0), 1f)) g.DrawPolygon(p, f);
    }

    bool FsGeholt(int i) { return Geholt != null && i < Geholt.Length && i < Strecke.Objekte.Count && Geholt[i]; }

    void FsRing(Graphics g, int i, bool puls)
    {
        if (i >= Strecke.Objekte.Count || FsGeholt(i)) return;
        Objekt o = Strecke.Objekte[i];
        float r = (puls ? 24 : 20) * Zoom;
        using (Pen p = new Pen(Color.FromArgb(220, 255, 170, 0), 2.5f)) g.DrawEllipse(p, SX(o.X) - r, SY(o.Y) - r, 2 * r, 2 * r);
    }

    void ZeichneFahrschule(Graphics g)
    {
        bool puls = ((long)(laufzeit / 0.45)) % 2 == 0;
        Color gruen = Color.FromArgb(40, 160, 80);
        bool offen = fsGeschafft < 0;

        // Markierungen auf der Strecke
        if (Modus == 0 && offen)
        {
            if (FsNr == 1) FsFahne(g, 450, 0, puls);
            if (FsNr == 2)
            {
                using (SolidBrush b = new SolidBrush(Color.FromArgb(puls ? 90 : 60, 255, 200, 0)))
                    g.FillRectangle(b, SX(fsZone), SY(-70), 200 * Zoom, 70 * Zoom);
                using (Pen p = new Pen(Color.FromArgb(200, 150, 0), Math.Max(1.5f, 2.5f * Zoom)))
                {
                    g.DrawLine(p, SX(fsZone), SY(0), SX(fsZone), SY(-70));
                    g.DrawLine(p, SX(fsZone + 200), SY(0), SX(fsZone + 200), SY(-70));
                }
            }
            if (FsNr == 3) FsFahne(g, 1900, 0, puls);
            if (FsNr == 4 && !float.IsNaN(fsUmdrehX)) FsFahne(g, fsUmdrehX - 100, (Hinten.Y + Vorne.Y) / 2 + Rad.R, puls);
            if (FsNr == 5) { FsRing(g, FS_STERN1, puls); FsRing(g, FS_STERN2, puls); }
            if (FsNr == 6) FsRing(g, FS_CHECK, puls);
            if (FsNr == 7) FsFahne(g, 4700, 0, puls);
            if (FsNr == 8) FsRing(g, FS_STERN3, puls);
        }
        RectangleF hf = FsRahmen();
        if (hf.Width > 0 && offen)
            using (Pen p = new Pen(puls ? Color.FromArgb(255, 120, 0) : Gelb, 3f)) g.DrawRectangle(p, hf.X - 3, hf.Y - 3, hf.Width + 6, hf.Height + 6);

        // Karte: unten, im Bau-Modus rechts neben der Werkzeugleiste
        const int KB = 540;
        float innen = KB - 36;
        string aufgabe = FsAufgabe[FsNr];
        string text = FsNr == 15 && !TeamOrdner ? FsTextLokal : FsText[FsNr];
        string zeile = aufgabe == null ? null : offen ? "\u00bb " + aufgabe : "GESCHAFFT! " + FsLob[FsNr];
        string zusatz = null;
        if (offen && Modus == 0 && FsNr >= 1 && FsNr <= 8)
        {
            if (Gestuerzt) zusatz = checkpoint != null ? "Gest\u00fcrzt? Enter = zum Checkpoint, R = Schritt neu starten" : "Gest\u00fcrzt? R = Schritt neu starten";
            else if (FsNr == 2 && FsMitteX() > fsZone + 200) zusatz = "Zu weit gerollt \u2013 R startet den Schritt neu.";
            else zusatz = "R = Schritt neu starten";
        }
        float hText = g.MeasureString(text, fsTextF, (int)innen).Height;
        float hZeile = zeile == null ? 0 : g.MeasureString(zeile, fHud, (int)innen).Height;
        float h = 12 + 16 + 26 + hText + 8 + (zeile != null ? hZeile + 6 : 0) + (zusatz != null ? 16 : 0) + 34;
        float px = Modus == 1 ? B - KB - 10 : (B - KB) / 2f;
        float py = (Modus == 1 ? H - 22 - 8 : H - 10) - h;
        FsKarte = new RectangleF(px, py, KB, h);
        using (SolidBrush b = new SolidBrush(Color.FromArgb(246, 22, 22, 26))) g.FillRectangle(b, FsKarte);
        using (Pen p = new Pen(Gelb, 2f)) g.DrawRectangle(p, px, py, KB, h);
        using (SolidBrush b = new SolidBrush(Gelb)) g.FillRectangle(b, px, py, 6, h);
        float x = px + 20, y = py + 12;
        g.DrawString("FAHRSCHULE \u00b7 SCHRITT " + (FsNr + 1) + " VON " + FsTitel.Length, fKlein, Brushes.Silver, x, y); y += 16;
        g.DrawString(FsTitel[FsNr], fsTitelF, gelbB, x - 1, y); y += 26;
        g.DrawString(text, fsTextF, Brushes.White, new RectangleF(x, y, innen, hText + 4)); y += hText + 8;
        if (zeile != null)
        {
            using (SolidBrush b = new SolidBrush(offen ? Gelb : Color.FromArgb(90, 230, 110))) g.DrawString(zeile, fHud, b, new RectangleF(x, y, innen, hZeile + 2));
            y += hZeile + 6;
        }
        if (zusatz != null) { g.DrawString(zusatz, fKlein, Brushes.Gainsboro, x, y); y += 16; }
        float ky = py + h - 32;
        fsKnopf[0] = FsKnopf(g, "\u2190 ZUR\u00dcCK", x, ky, 96, false, FsNr > 0);
        fsKnopf[1] = FsKnopf(g, "BEENDEN (Esc)", x + 104, ky, 112, false, true);
        bool info = aufgabe == null;
        string weiter = FsNr == FsTitel.Length - 1 ? "FERTIG (Enter)" : info ? "WEITER (Enter)" : offen ? "\u00dcBERSPRINGEN" : "WEITER";
        fsKnopf[2] = FsKnopf(g, weiter, px + KB - 18 - 140, ky, 140, info || !offen, true);
    }

    RectangleF FsKnopf(Graphics g, string text, float x, float y, float w, bool gelbAn, bool sichtbar)
    {
        if (!sichtbar) return RectangleF.Empty;
        RectangleF r = new RectangleF(x, y, w, 22);
        using (SolidBrush b = new SolidBrush(gelbAn ? Gelb : Color.FromArgb(58, 58, 66))) g.FillRectangle(b, r);
        SizeF sz = g.MeasureString(text, fKnopf);
        g.DrawString(text, fKnopf, gelbAn ? Brushes.Black : Brushes.White, x + (w - sz.Width) / 2, y + (22 - sz.Height) / 2);
        return r;
    }

    // ================= Zeichnen =================
    static string FormatZeit(double s)
    {
        int m = (int)(s / 60);
        return m + ":" + (s - m * 60).ToString("00.00", INV).Replace('.', ',');
    }

    public void Zeichne(Graphics g)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.Clear(Color.White);
        float wx0 = WeltX(0), wx1 = WeltX(B), wy0 = WeltY(HUD), wy1 = WeltY(H);

        // Raster im Hintergrund
        float abst = Zoom < 0.45f ? 200f : 50f;
        using (Pen p = new Pen(Modus == 1 ? Color.FromArgb(228, 232, 238) : Color.FromArgb(240, 242, 246), 1f))
        {
            for (float x = (float)Math.Floor(wx0 / abst) * abst; x <= wx1; x += abst) g.DrawLine(p, SX(x), HUD, SX(x), H);
            for (float y = (float)Math.Floor(wy0 / abst) * abst; y <= wy1; y += abst) g.DrawLine(p, 0, SY(y), B, SY(y));
        }

        // Linien: erst Landschaft (grau), dann Fahrlinien (schwarz)
        float rand = 30f / Zoom;
        for (int art = 1; art >= 0; art--)
            using (Pen p = new Pen(art == 1 ? Color.FromArgb(170, 170, 176) : Color.FromArgb(20, 20, 24), Math.Max(1.2f, 2f * Zoom)))
            {
                p.StartCap = p.EndCap = LineCap.Round;
                foreach (Seg s in Strecke.Linien)
                {
                    if ((art == 1) != s.Deko) continue;
                    if (Math.Max(s.X1, s.X2) < wx0 - rand || Math.Min(s.X1, s.X2) > wx1 + rand) continue;
                    if (Math.Max(s.Y1, s.Y2) < wy0 - rand || Math.Min(s.Y1, s.Y2) > wy1 + rand) continue;
                    g.DrawLine(p, SX(s.X1), SY(s.Y1), SX(s.X2), SY(s.Y2));
                }
            }

        for (int i = 0; i < Strecke.Objekte.Count; i++)
        {
            Objekt o = Strecke.Objekte[i];
            if (o.X < wx0 - 40 || o.X > wx1 + 40 || o.Y < wy0 - 40 || o.Y > wy1 + 40) continue;
            bool geholt = Modus == 0 && Geholt != null && i < Geholt.Length && Geholt[i];
            ZeichneObjekt(g, o, geholt);
        }

        if (Modus == 1)
        {
            ZeichneStartMarke(g);
            ZeichneVorschau(g);
        }
        else ZeichneFahrrad(g);
        ZeichneEffekte(g);

        if (Modus == 1) ZeichneWerkzeuge(g);
        ZeichneHud(g);
        ZeichneHinweise(g);
    }

    void ZeichneObjekt(Graphics g, Objekt o, bool geholt)
    {
        float x = SX(o.X), y = SY(o.Y), z = Zoom;
        switch (o.Art)
        {
            case 0:
                PointF[] st = Stern(x, y, 11f * z, 4.6f * z);
                if (geholt)
                    using (Pen p = new Pen(Color.FromArgb(215, 215, 220), 1.5f)) g.DrawPolygon(p, st);
                else
                {
                    using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 206, 0))) g.FillPolygon(b, st);
                    using (Pen p = new Pen(Color.FromArgb(185, 130, 0), 1.5f)) g.DrawPolygon(p, st);
                }
                break;
            case 1:
                using (Pen p = new Pen(Color.FromArgb(90, 90, 96), Math.Max(1.5f, 2f * z))) g.DrawLine(p, x, y + 14 * z, x, y - 18 * z);
                using (SolidBrush b = new SolidBrush(geholt ? Color.FromArgb(60, 185, 95) : Color.FromArgb(40, 120, 235)))
                    g.FillPolygon(b, new PointF[] { new PointF(x, y - 18 * z), new PointF(x + 16 * z, y - 12 * z), new PointF(x, y - 6 * z) });
                break;
            case 2:
                using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 186, 30))) g.FillEllipse(b, x - 12 * z, y - 12 * z, 24 * z, 24 * z);
                using (Pen p = new Pen(Color.FromArgb(200, 120, 0), 1.5f)) g.DrawEllipse(p, x - 12 * z, y - 12 * z, 24 * z, 24 * z);
                {
                    GraphicsState s = g.Save();
                    g.TranslateTransform(x, y);
                    g.RotateTransform(o.W * 57.29578f);
                    using (SolidBrush b = new SolidBrush(Color.White))
                        g.FillPolygon(b, new PointF[] { new PointF(8 * z, 0), new PointF(-2 * z, -6 * z), new PointF(-2 * z, -2.5f * z), new PointF(-7 * z, -2.5f * z), new PointF(-7 * z, 2.5f * z), new PointF(-2 * z, 2.5f * z), new PointF(-2 * z, 6 * z) });
                    g.Restore(s);
                }
                break;
            case 3:
                using (Pen p = new Pen(Color.FromArgb(150, 20, 20), Math.Max(1.5f, 2f * z)))
                    for (int k = 0; k < 8; k++)
                    {
                        double a = k * Math.PI / 4;
                        g.DrawLine(p, x + (float)Math.Cos(a) * 8 * z, y + (float)Math.Sin(a) * 8 * z, x + (float)Math.Cos(a) * 13 * z, y + (float)Math.Sin(a) * 13 * z);
                    }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(210, 35, 35))) g.FillEllipse(b, x - 10 * z, y - 10 * z, 20 * z, 20 * z);
                using (SolidBrush b = new SolidBrush(Color.FromArgb(150, 255, 255, 255))) g.FillEllipse(b, x - 6 * z, y - 6 * z, 5 * z, 5 * z);
                break;
        }
    }

    static PointF[] Stern(float x, float y, float ra, float ri)
    {
        PointF[] p = new PointF[10];
        for (int i = 0; i < 10; i++)
        {
            double a = -Math.PI / 2 + i * Math.PI / 5;
            float r = i % 2 == 0 ? ra : ri;
            p[i] = new PointF(x + (float)Math.Cos(a) * r, y + (float)Math.Sin(a) * r);
        }
        return p;
    }

    // Punkt im Fahrrad-Koordinatensystem (a entlang Hinten->Vorne, b nach oben zum Fahrer)
    PointF Lokal(float a, float b)
    {
        float ux = Vorne.X - Hinten.X, uy = Vorne.Y - Hinten.Y;
        float l = (float)Math.Sqrt(ux * ux + uy * uy);
        if (l < 0.01f) { ux = Richtung; uy = 0; l = 1; }
        ux /= l; uy /= l;
        float vx = uy * Richtung, vy = -ux * Richtung;
        float s = l / L_RF;
        return new PointF(Hinten.X + (ux * a + vx * b) * s, Hinten.Y + (uy * a + vy * b) * s);
    }

    PointF W2S(PointF p) { return S(p.X, p.Y); }

    // zweiteiliges Gelenk (Knie, Ellbogen): Punkt zwischen a und b, zur Seite (sx, sy) hin gebeugt
    static PointF Gelenk(PointF a, PointF b, float l1, float l2, float sx, float sy)
    {
        float dx = b.X - a.X, dy = b.Y - a.Y;
        float d = (float)Math.Sqrt(dx * dx + dy * dy);
        d = Math.Max(0.01f, Math.Min(d, l1 + l2 - 0.01f));
        float x = (l1 * l1 - l2 * l2 + d * d) / (2 * d);
        float hh = (float)Math.Sqrt(Math.Max(0, l1 * l1 - x * x));
        float ux = dx / d, uy = dy / d;
        float nx = -uy, ny = ux;
        if (nx * sx + ny * sy < 0) { nx = -nx; ny = -ny; }
        return new PointF(a.X + ux * x + nx * hh, a.Y + uy * x + ny * hh);
    }

    void ZeichneFahrrad(Graphics g)
    {
        float z = Zoom;
        using (Pen reifen = new Pen(Color.FromArgb(25, 25, 30), Math.Max(1.5f, 3f * z)))
        using (Pen speiche = new Pen(Color.FromArgb(150, 150, 158), Math.Max(1f, 1f * z)))
            foreach (Rad r in new Rad[] { Hinten, Vorne })
            {
                float x = SX(r.X), y = SY(r.Y), rr = Rad.R * z;
                for (int k = 0; k < 3; k++)
                {
                    double a = r.Winkel + k * Math.PI / 3;
                    float cx = (float)Math.Cos(a) * rr * 0.85f, cy = (float)Math.Sin(a) * rr * 0.85f;
                    g.DrawLine(speiche, x - cx, y - cy, x + cx, y + cy);
                }
                g.DrawEllipse(reifen, x - rr, y - rr, rr * 2, rr * 2);
            }

        // Rahmen
        PointF R = W2S(new PointF(Hinten.X, Hinten.Y)), F = W2S(new PointF(Vorne.X, Vorne.Y));
        PointF C = W2S(Lokal(21, 3)), Sz = W2S(Lokal(12, 23)), T = W2S(Lokal(38, 24)), Hb = W2S(Lokal(35, 31));
        using (Pen p = new Pen(Color.FromArgb(205, 40, 40), Math.Max(1.5f, 2.6f * z)))
        {
            p.StartCap = p.EndCap = LineCap.Round;
            g.DrawLines(p, new PointF[] { R, C, Sz, R });
            g.DrawLine(p, C, T); g.DrawLine(p, Sz, T); g.DrawLine(p, T, F);
        }
        using (Pen p = new Pen(Color.FromArgb(40, 40, 46), Math.Max(1.5f, 2.6f * z)))
        {
            p.StartCap = p.EndCap = LineCap.Round;
            g.DrawLine(p, T, Hb);
            g.DrawLine(p, W2S(Lokal(8, 25)), W2S(Lokal(17, 25)));
        }

        // Fahrer
        using (Pen p = new Pen(Color.FromArgb(30, 30, 36), Math.Max(1.5f, 2.8f * z)))
        {
            p.StartCap = p.EndCap = LineCap.Round;
            p.LineJoin = LineJoin.Round;
            PointF kopf = S(Kopf.X, Kopf.Y);
            if (!Gestuerzt)
            {
                PointF hu = W2S(Lokal(13, 29));
                float dx = kopf.X - hu.X, dy = kopf.Y - hu.Y, dl = Math.Max(0.01f, (float)Math.Sqrt(dx * dx + dy * dy));
                PointF schulter = new PointF(kopf.X - dx / dl * 9 * z, kopf.Y - dy / dl * 9 * z);
                g.DrawLine(p, hu, schulter);
                // Arme zum Lenker (Ellbogen nach hinten-unten)
                PointF nachHinten = W2S(Lokal(-20, -10)), mitte = W2S(Lokal(0, 0));
                PointF ell = Gelenk(schulter, Hb, 12 * z, 12 * z, nachHinten.X - mitte.X, nachHinten.Y - mitte.Y);
                g.DrawLines(p, new PointF[] { schulter, ell, Hb });
                // Beine zu den Pedalen (Knie nach vorne)
                PointF vor = W2S(Lokal(40, 30));
                for (int k = 0; k < 2; k++)
                {
                    double a = Hinten.Winkel * 0.5 * Richtung + k * Math.PI;
                    PointF ped = W2S(Lokal(21 + (float)Math.Cos(a) * 6f, 3 + (float)Math.Sin(a) * 6f));
                    PointF knie = Gelenk(hu, ped, 15 * z, 14 * z, vor.X - hu.X, vor.Y - hu.Y);
                    using (Pen bein = new Pen(k == 0 ? Color.FromArgb(30, 30, 36) : Color.FromArgb(90, 90, 98), p.Width))
                    {
                        bein.StartCap = bein.EndCap = LineCap.Round;
                        g.DrawLines(bein, new PointF[] { hu, knie, ped });
                    }
                }
            }
            else
            {
                // gestuerzt: Fahrer als Puppe
                PointF hu = S(Huefte.X, Huefte.Y);
                g.DrawLine(p, kopf, hu);
                float dx = hu.X - kopf.X, dy = hu.Y - kopf.Y, dl = Math.Max(0.01f, (float)Math.Sqrt(dx * dx + dy * dy));
                dx /= dl; dy /= dl;
                foreach (double w in new double[] { 0.45, -0.35 })
                {
                    float c = (float)Math.Cos(w), s = (float)Math.Sin(w);
                    g.DrawLine(p, hu.X, hu.Y, hu.X + (dx * c - dy * s) * 26 * z, hu.Y + (dx * s + dy * c) * 26 * z);
                }
                PointF br = new PointF(kopf.X + dx * 10 * z, kopf.Y + dy * 10 * z);
                foreach (double w in new double[] { 1.3, -1.1 })
                {
                    float c = (float)Math.Cos(w), s = (float)Math.Sin(w);
                    g.DrawLine(p, br.X, br.Y, br.X + (dx * c - dy * s) * 20 * z, br.Y + (dx * s + dy * c) * 20 * z);
                }
            }
            float kr = 7f * z;
            g.FillEllipse(Brushes.White, kopf.X - kr, kopf.Y - kr, kr * 2, kr * 2);
            g.DrawEllipse(p, kopf.X - kr, kopf.Y - kr, kr * 2, kr * 2);
        }
    }

    void ZeichneStartMarke(Graphics g)
    {
        float x = SX(Strecke.StartX), y = SY(Strecke.StartY), z = Zoom, h = L_RF / 2 * z, r = Rad.R * z;
        using (Pen p = new Pen(Color.FromArgb(60, 170, 90), Math.Max(1.5f, 2f * z)))
        {
            p.DashPattern = new float[] { 3f, 2f };
            g.DrawEllipse(p, x - h - r, y - r, r * 2, r * 2);
            g.DrawEllipse(p, x + h - r, y - r, r * 2, r * 2);
            g.DrawLine(p, x - h, y, x + 2 * z, y - 40 * z);
            g.DrawLine(p, x + h, y, x + 2 * z, y - 40 * z);
        }
        using (SolidBrush b = new SolidBrush(Color.FromArgb(60, 170, 90))) g.DrawString("START", fKlein, b, x - 16, y - 40 * z - 18);
    }

    void ZeichneVorschau(Graphics g)
    {
        float mx = SX(MausX), my = SY(MausY);
        if (zeichnen && (Werkzeug == 1 || Werkzeug == 3))
            using (Pen p = new Pen(Werkzeug == 3 ? Color.FromArgb(170, 170, 176) : Color.FromArgb(20, 20, 24), Math.Max(1.2f, 2f * Zoom)))
            {
                p.DashPattern = new float[] { 4f, 2f };
                g.DrawLine(p, SX(ankerX), SY(ankerY), mx, my);
            }
        if (zeichnen && Werkzeug == 7)
            using (Pen p = new Pen(Color.FromArgb(200, 120, 0), 2f)) g.DrawLine(p, SX(ankerX), SY(ankerY), mx, my);
        if (Werkzeug == 4 && my > HUD)
            using (Pen p = new Pen(Color.FromArgb(220, 60, 60), 1.5f)) g.DrawEllipse(p, mx - 12, my - 12, 24, 24);
        if (Werkzeug == 5 || Werkzeug == 6 || Werkzeug == 7 || Werkzeug == 8)
            if (!zeichnen && my > HUD && mx > 50)
            {
                GraphicsState s = g.Save();
                ZeichneObjekt(g, new Objekt(Werkzeug == 5 ? 0 : Werkzeug == 6 ? 1 : Werkzeug == 7 ? 2 : 3, MausX, MausY, 0), true);
                g.Restore(s);
            }
    }

    void ZeichneEffekte(Graphics g)
    {
        foreach (float[] e in effekte)
        {
            float x = SX(e[0]), y = SY(e[1]), t = e[2] / 0.8f;
            int a = (int)(255 * (1 - t));
            if (e[3] == 0)
                using (Pen p = new Pen(Color.FromArgb(a, 255, 190, 0), 2f))
                    for (int k = 0; k < 8; k++)
                    {
                        double w = k * Math.PI / 4;
                        float r1 = (8 + 30 * t) * Zoom, r2 = r1 + 6 * Zoom;
                        g.DrawLine(p, x + (float)Math.Cos(w) * r1, y + (float)Math.Sin(w) * r1, x + (float)Math.Cos(w) * r2, y + (float)Math.Sin(w) * r2);
                    }
            else if (e[3] == 1)
            {
                float r = (10 + 70 * t) * Zoom;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(Math.Max(0, a - 40), 255, 140, 20))) g.FillEllipse(b, x - r, y - r, r * 2, r * 2);
                float r2 = r * 0.6f;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(Math.Max(0, a - 60), 255, 230, 120))) g.FillEllipse(b, x - r2, y - r2, r2 * 2, r2 * 2);
            }
            else
            {
                float r = (10 + 40 * t) * Zoom;
                using (Pen p = new Pen(Color.FromArgb(a, 60, 185, 95), 2f)) g.DrawEllipse(p, x - r, y - r, r * 2, r * 2);
            }
        }
    }

    void ZeichneWerkzeuge(Graphics g)
    {
        Rectangle alles = new Rectangle(2, HUD + 4, 46, WerkzeugFeld(9).Bottom - HUD + 4);
        using (SolidBrush b = new SolidBrush(Color.FromArgb(235, 34, 34, 40))) g.FillRectangle(b, alles);
        for (int i = 0; i < 10; i++)
        {
            Rectangle r = WerkzeugFeld(i);
            bool an = i == Werkzeug;
            using (SolidBrush b = new SolidBrush(an ? Gelb : Color.FromArgb(58, 58, 66))) g.FillRectangle(b, r);
            Color c = an ? Color.Black : Color.White;
            float cx = r.X + 17, cy = r.Y + 17;
            using (Pen p = new Pen(i == 2 || i == 3 ? Color.FromArgb(150, 150, 156) : c, 2.2f))
            {
                p.StartCap = p.EndCap = LineCap.Round;
                if (i == 0 || i == 2)
                {
                    PointF[] k = { new PointF(cx - 10, cy + 6), new PointF(cx - 5, cy - 2), new PointF(cx, cy + 3), new PointF(cx + 5, cy - 4), new PointF(cx + 10, cy) };
                    g.DrawCurve(p, k);
                }
                else if (i == 1 || i == 3) g.DrawLine(p, cx - 10, cy + 7, cx + 10, cy - 7);
                else if (i == 4)
                {
                    g.DrawRectangle(p, cx - 9, cy - 5, 18, 10);
                    g.DrawLine(p, cx - 1, cy - 5, cx - 1, cy + 5);
                }
                else if (i == 9)
                {
                    g.DrawEllipse(p, cx - 11, cy, 8, 8); g.DrawEllipse(p, cx + 3, cy, 8, 8);
                    g.DrawLine(p, cx - 7, cy + 4, cx, cy - 6); g.DrawLine(p, cx + 7, cy + 4, cx, cy - 6);
                }
            }
            if (i >= 5 && i <= 8)
            {
                float zoom = Zoom; Zoom = 0.8f;
                float ax = CamX, ay = CamY;
                CamX = 0; CamY = 0;
                Objekt o = new Objekt(i == 5 ? 0 : i == 6 ? 1 : i == 7 ? 2 : 3, WeltX((int)cx + (i == 6 ? -4 : 0)), WeltY((int)cy + (i == 6 ? 3 : 0)), 0);
                ZeichneObjekt(g, o, false);
                Zoom = zoom; CamX = ax; CamY = ay;
            }
            using (SolidBrush b = new SolidBrush(an ? Color.FromArgb(80, 60, 0) : Color.FromArgb(170, 170, 176)))
                g.DrawString(WerkzeugTasten[i], fKlein, b, r.Right - 10, r.Bottom - 14);
        }
    }

    Rectangle Knopf(Graphics g, string id, string text, int rechts, int breite, bool aktiv)
    {
        Rectangle r = new Rectangle(rechts - breite, 5, breite, 22);
        using (SolidBrush b = new SolidBrush(aktiv ? Gelb : Color.FromArgb(58, 58, 66))) g.FillRectangle(b, r);
        SizeF sz = g.MeasureString(text, fKnopf);
        g.DrawString(text, fKnopf, aktiv ? Brushes.Black : Brushes.White, r.X + (r.Width - sz.Width) / 2, r.Y + (r.Height - sz.Height) / 2);
        Knoepfe.Add(new KeyValuePair<string, Rectangle>(id, r));
        return r;
    }

    void ZeichneHud(Graphics g)
    {
        using (SolidBrush b = new SolidBrush(Color.FromArgb(22, 22, 26))) g.FillRectangle(b, 0, 0, B, HUD);
        g.DrawString("MINI RIDER", fHud, gelbB, 10, 7);
        string name = Strecke.Name + (Geaendert ? " *" : "");
        if (name.Length > 26) name = name.Substring(0, 25) + ".";
        g.DrawString(name, fHud, Brushes.White, 104, 7);
        float x = 112 + Math.Max(150, g.MeasureString(name, fHud).Width);
        if (Modus == 0)
        {
            using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 206, 0))) g.FillPolygon(b, Stern(x + 7, 16, 7, 3));
            g.DrawString(Gesammelt() + "/" + Strecke.Sterne, fHud, Brushes.White, x + 16, 7);
            g.DrawString(FormatZeit(Fertig ? EndZeit : Zeit), fHud, Brushes.White, x + 66, 7);
        }
        else
        {
            g.DrawString(WerkzeugNamen[Werkzeug] + " (" + WerkzeugTasten[Werkzeug] + ")" + (RasterAn ? "  \u00b7  Raster an" : ""), fHud, gelbB, x, 7);
        }
        Knoepfe.Clear();
        int r = B - 4;
        Knopf(g, "x", "X", r, 26, false); r -= 30;
        Knopf(g, "hilfe", "?", r, 24, Hilfe); r -= 28;
        Knopf(g, "speichern", "Speichern", r, 78, false); r -= 82;
        Rectangle sk = Knopf(g, "strecken", "Strecken", r, 92, false); r -= 100;
        g.FillPolygon(Brushes.White, new PointF[] { new PointF(sk.Right - 14, sk.Y + 9), new PointF(sk.Right - 6, sk.Y + 9), new PointF(sk.Right - 10, sk.Y + 14) });
        Knopf(g, "bauen", "Bauen", r, 58, Modus == 1); r -= 60;
        Knopf(g, "fahren", "Fahren", r, 58, Modus == 0);
    }

    void Text(Graphics g, string s, Font f, Color c, float y)
    {
        SizeF sz = g.MeasureString(s, f);
        float x = (B - sz.Width) / 2f;
        using (SolidBrush sh = new SolidBrush(Color.FromArgb(120, 255, 255, 255))) g.DrawString(s, f, sh, x + 2, y + 2);
        using (SolidBrush b = new SolidBrush(c)) g.DrawString(s, f, b, x, y);
    }

    void Tafel(Graphics g, int w, int h, out int px, out int py)
    {
        px = (B - w) / 2; py = (HUD + H - h) / 2;
        using (SolidBrush b = new SolidBrush(Color.FromArgb(248, 22, 22, 26))) g.FillRectangle(b, px, py, w, h);
        using (Pen p = new Pen(Gelb, 2f)) g.DrawRectangle(p, px, py, w, h);
    }

    void ZeichneHinweise(Graphics g)
    {
        Color dunkel = Color.FromArgb(30, 30, 36);
        if (Modus == 0)
        {
            if (laufzeit < hinweisBis && !Gestuerzt && !Fertig && !Fahrschule)
                Text(g, "\u2191 Gas   \u2193 Bremse   \u2190 \u2192 lehnen   Z umdrehen   Enter Checkpoint   Tab bauen   F2 Fahrschule", fHud, dunkel, H - 30);
            if (Gestuerzt && laufzeit - SturzZeit > 0.4)
            {
                Text(g, "Gest\u00fcrzt!", fGross, Color.FromArgb(200, 40, 40), HUD + 50);
                if (Fahrschule && FsNr >= 1 && FsNr <= 8)
                    Text(g, checkpoint != null ? "Enter = zur\u00fcck zum Checkpoint   \u00b7   R = Schritt neu starten" : "Enter oder R = Schritt neu starten", fHud, dunkel, HUD + 108);
                else Text(g, checkpoint != null ? "Enter = zur\u00fcck zum Checkpoint   \u00b7   R = von vorn" : "Enter oder R = von vorn", fHud, dunkel, HUD + 108);
            }
            if (Fertig && !Fahrschule) ZeichneZiel(g);
            if (Pause) Text(g, "PAUSE  \u00b7  Leertaste = weiter", fMittel, dunkel, HUD + 60);
            if (Strecke.Sterne == 0 && laufzeit < hinweisBis)
                Text(g, "Freie Fahrt: Diese Strecke hat keine Sterne", fKlein, dunkel, HUD + 10);
        }
        else
        {
            using (SolidBrush b = new SolidBrush(Color.FromArgb(230, 34, 34, 40))) g.FillRectangle(b, 0, H - 22, B, 22);
            string h = "Linke Maus: zeichnen   \u00b7   Rechte Maus oder Leertaste: verschieben   \u00b7   Mausrad: Zoom   \u00b7   Strg+Z / Strg+Y   \u00b7   G Raster   \u00b7   Entf leeren   \u00b7   Tab fahren";
            SizeF sz = g.MeasureString(h, fKlein);
            g.DrawString(h, fKlein, Brushes.Gainsboro, (B - sz.Width) / 2, H - 18);
            if (Werkzeug == 7) Text(g, "Boost: klicken und in die gew\u00fcnschte Richtung ziehen", fKlein, dunkel, HUD + 8);
        }
        if (laufzeit < meldungBis)
        {
            SizeF sz = g.MeasureString(meldung, fHud);
            float x = (B - sz.Width) / 2 - 12, y = Fahrschule ? HUD + 10 : H - (Modus == 1 ? 60 : 70);
            using (SolidBrush b = new SolidBrush(Color.FromArgb(230, 22, 22, 26))) g.FillRectangle(b, x, y, sz.Width + 24, 28);
            using (SolidBrush b = new SolidBrush(Gelb)) g.DrawString(meldung, fHud, b, x + 12, y + 5);
        }
        if (Fahrschule) ZeichneFahrschule(g);
        if (Hilfe) ZeichneHilfe(g);
    }

    void ZeichneZiel(Graphics g)
    {
        List<Eintrag> l = Bestenliste;
        int zeilen = l == null ? 0 : Math.Min(5, l.Count);
        int px, py;
        Tafel(g, 380, 150 + zeilen * 22, out px, out py);
        using (SolidBrush b = new SolidBrush(Gelb)) g.DrawString("GESCHAFFT!", fMittel, b, px + 20, py + 12);
        g.DrawString("Zeit " + FormatZeit(EndZeit), fMittel, Brushes.White, px + 200, py + 12);
        float y = py + 58;
        if (l != null && l.Count > 0)
        {
            int platz = l.FindIndex(e => e.Neu) + 1;
            g.DrawString(platz > 0 ? "Bestenliste \u00b7 du bist auf Platz " + platz + " von " + l.Count : "Bestenliste", fKlein, Brushes.Silver, px + 22, y);
            y += 18;
            for (int i = 0; i < zeilen; i++)
            {
                string n = l[i].Name.Length > 18 ? l[i].Name.Substring(0, 17) + "." : l[i].Name;
                g.DrawString(string.Format("{0}. {1,-18} {2}", i + 1, n, FormatZeit(l[i].Zeit)), fListe, l[i].Neu ? gelbB : Brushes.White, px + 22, y);
                y += 22;
            }
        }
        if (BestenHinweis.Length > 0) g.DrawString(BestenHinweis, fKlein, Brushes.Silver, px + 22, y + 2);
        g.DrawString("Enter = nochmal   \u00b7   Tab = bauen   \u00b7   Strecken = andere Strecke", fKlein, Brushes.Gainsboro, px + 22, py + 150 + zeilen * 22 - 26);
    }

    void ZeichneHilfe(Graphics g)
    {
        int px, py;
        Tafel(g, 600, 330, out px, out py);
        using (SolidBrush b = new SolidBrush(Gelb))
        {
            g.DrawString("FAHREN", fHud, b, px + 24, py + 16);
            g.DrawString("BAUEN", fHud, b, px + 310, py + 16);
        }
        string[] fahren = {
            "\u2191 / W     Gas", "\u2193 / S     Bremse", "\u2190 / A     nach hinten lehnen", "\u2192 / D     nach vorn lehnen",
            "Z           umdrehen", "Enter      zum letzten Checkpoint", "R            von vorn", "Leertaste  Pause", "Mausrad    Zoom",
            "F2          Fahrschule (Tutorial)", "Alle Sterne sammeln = Ziel.", "Blaue Fahne = Checkpoint,", "gelber Kreis = Boost, rot = Bombe." };
        string[] bauen = {
            "Q  Stift        W  Linie", "A  Landschaft (Stift)", "S  Landschaft (Linie)", "E  Radierer", "1  Stern   2  Checkpoint",
            "3  Boost    4  Bombe   5  Start", "Rechte Maus: verschieben", "Mausrad: Zoom", "G  Raster an/aus", "Strg+Z / Strg+Y", "Strg+S  speichern",
            "Graue Landschaft hat keine", "Kollision, nur Deko." };
        for (int i = 0; i < fahren.Length; i++) g.DrawString(fahren[i], fKlein, Brushes.White, px + 24, py + 44 + i * 20);
        for (int i = 0; i < bauen.Length; i++) g.DrawString(bauen[i], fKlein, Brushes.White, px + 310, py + 44 + i * 20);
        g.DrawString("Strecken werden " + (TeamOrdner ? "im gemeinsamen Ordner" : "lokal") + " gespeichert \u00b7 F1 / ? schlie\u00dft", fKlein, Brushes.Silver, px + 24, py + 305);
        HilfeFahrschule = new Rectangle(px + 600 - 24 - 170, py + 298, 170, 24);
        g.FillRectangle(gelbB, HilfeFahrschule);
        SizeF fz = g.MeasureString("FAHRSCHULE STARTEN (F2)", fKnopf);
        g.DrawString("FAHRSCHULE STARTEN (F2)", fKnopf, Brushes.Black, HilfeFahrschule.X + (170 - fz.Width) / 2, HilfeFahrschule.Y + (24 - fz.Height) / 2);
    }
}

// ================= Fenster =================
public class RiderFenster : Form
{
    [System.Runtime.InteropServices.DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);
    [System.Runtime.InteropServices.DllImport("winmm.dll")] static extern uint timeEndPeriod(uint ms);

    Spiel spiel;
    System.Windows.Forms.Timer takt = new System.Windows.Forms.Timer();
    Stopwatch uhr = new Stopwatch();
    double letzte;
    bool ziehen;
    Point zugStart;

    public RiderFenster(string status, string lokal, string name)
    {
        try { timeBeginPeriod(1); } catch { }
        spiel = new Spiel(status, lokal, name);
        Text = "Mini Rider";
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(Spiel.B, Spiel.H);
        DoubleBuffered = true;
        KeyPreview = true;
        BackColor = Color.White;
        takt.Interval = 15;
        takt.Tick += (s, e) =>
        {
            double t = uhr.Elapsed.TotalSeconds;
            spiel.Schritt((float)(t - letzte));
            letzte = t;
            Invalidate();
        };
        uhr.Start();
        takt.Start();
    }

    protected override void OnShown(EventArgs e) { base.OnShown(e); Activate(); }
    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) { spiel.Zeichne(e.Graphics); }
    protected override bool IsInputKey(Keys keyData) { return true; }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (keyData == Keys.Tab) { spiel.Modus_Wechseln(); return true; }
        if (keyData == (Keys.Control | Keys.S)) { Speichern(true); return true; }
        if (keyData == Keys.F2) { if (spiel.Fahrschule) spiel.BeendeFahrschule(); else spiel.StarteFahrschule(); return true; }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        spiel.BeendeFahrschule();       // Uebungsstrecke verwerfen, eigene Strecke zurueckholen
        if (spiel.Geaendert)
        {
            DialogResult r = MessageBox.Show(this, "Die Strecke wurde ge\u00e4ndert. Vorher speichern?", "Mini Rider", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            if (r == DialogResult.Cancel) { e.Cancel = true; return; }
            if (r == DialogResult.Yes && !Speichern(false)) { e.Cancel = true; return; }
        }
        base.OnFormClosing(e);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        try { timeEndPeriod(1); } catch { }
        base.OnFormClosed(e);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        Taste(e.KeyCode, true);
        if (e.KeyCode == Keys.Escape) { if (spiel.Fahrschule) spiel.BeendeFahrschule(); else Close(); return; }
        if (e.KeyCode == Keys.F1) spiel.Hilfe = !spiel.Hilfe;
        if (spiel.Modus == 0)
        {
            switch (e.KeyCode)
            {
                case Keys.Z: spiel.Umdrehen(); break;
                case Keys.Enter: if (spiel.Fahrschule) spiel.FsEnter(); else spiel.ZumCheckpoint(); break;
                case Keys.R: case Keys.Back: if (spiel.Fahrschule) spiel.FsNeustart(); else spiel.Starten(); break;
                case Keys.Space: case Keys.P: if (!spiel.Fertig) spiel.Pause = !spiel.Pause; break;
            }
        }
        else
        {
            if (e.KeyCode == Keys.Enter && spiel.Fahrschule) spiel.FsEnter();
            else if (e.Control && e.KeyCode == Keys.Z) spiel.Rueckgaengig();
            else if (e.Control && e.KeyCode == Keys.Y) spiel.Wiederholen();
            else if (!e.Control)
            {
                int w = -1;
                switch (e.KeyCode)
                {
                    case Keys.Q: w = 0; break;
                    case Keys.W: w = 1; break;
                    case Keys.A: w = 2; break;
                    case Keys.S: w = 3; break;
                    case Keys.E: w = 4; break;
                    case Keys.D1: case Keys.NumPad1: w = 5; break;
                    case Keys.D2: case Keys.NumPad2: w = 6; break;
                    case Keys.D3: case Keys.NumPad3: w = 7; break;
                    case Keys.D4: case Keys.NumPad4: w = 8; break;
                    case Keys.D5: case Keys.NumPad5: w = 9; break;
                    case Keys.G: spiel.RasterAn = !spiel.RasterAn; break;
                    case Keys.Space: spiel.Leertaste = true; break;
                    case Keys.Delete:
                        if (MessageBox.Show(this, "Alle Linien und Objekte dieser Strecke l\u00f6schen?", "Mini Rider", MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes) spiel.Leeren();
                        break;
                }
                if (w >= 0) spiel.Werkzeug = w;
            }
        }
        e.Handled = true;
        base.OnKeyDown(e);
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        Taste(e.KeyCode, false);
        if (e.KeyCode == Keys.Space) spiel.Leertaste = false;
        base.OnKeyUp(e);
    }

    void Taste(Keys k, bool an)
    {
        if (spiel.Modus == 0)
        {
            if (k == Keys.Up || k == Keys.W) spiel.Gas = an;
            else if (k == Keys.Down || k == Keys.S) spiel.Bremse = an;
            else if (k == Keys.Left || k == Keys.A) spiel.Links = an;
            else if (k == Keys.Right || k == Keys.D) spiel.Rechts = an;
        }
        else
        {
            if (k == Keys.Left) spiel.PanLinks = an;
            else if (k == Keys.Right) spiel.PanRechts = an;
            else if (k == Keys.Up) spiel.PanHoch = an;
            else if (k == Keys.Down) spiel.PanRunter = an;
        }
    }

    protected override void OnDeactivate(EventArgs e)
    {
        spiel.Gas = spiel.Bremse = spiel.Links = spiel.Rechts = false;
        spiel.PanLinks = spiel.PanRechts = spiel.PanHoch = spiel.PanRunter = spiel.Leertaste = false;
        base.OnDeactivate(e);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Y < Spiel.HUD)
        {
            if (e.Button != MouseButtons.Left) return;
            foreach (KeyValuePair<string, Rectangle> k in spiel.Knoepfe)
                if (k.Value.Contains(e.Location)) { Knopf(k.Key, k.Value); return; }
            ziehen = true;
            zugStart = e.Location;
            return;
        }
        if (spiel.Hilfe)
        {
            spiel.Hilfe = false;
            if (e.Button == MouseButtons.Left && spiel.HilfeFahrschule.Contains(e.Location) && !spiel.Fahrschule) spiel.StarteFahrschule();
            return;
        }
        if (e.Button == MouseButtons.Left && spiel.FsKlick(e.X, e.Y)) return;
        if (spiel.Modus != 1) return;
        if (e.Button == MouseButtons.Left)
        {
            int w = spiel.WerkzeugBei(e.X, e.Y);
            if (w >= 0) { spiel.Werkzeug = w; return; }
        }
        Capture = true;
        spiel.MausRunter(e.X, e.Y, e.Button == MouseButtons.Right || e.Button == MouseButtons.Middle);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (ziehen) { Left += e.X - zugStart.X; Top += e.Y - zugStart.Y; return; }
        Cursor c = spiel.Modus == 1 && e.Y > Spiel.HUD && spiel.WerkzeugBei(e.X, e.Y) < 0 ? (spiel.Verschieben ? Cursors.SizeAll : Cursors.Cross) : Cursors.Default;
        if (Cursor != c) Cursor = c;
        if (spiel.Modus == 1) spiel.MausBewegt(e.X, e.Y);
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        if (ziehen) { ziehen = false; return; }
        Capture = false;
        if (spiel.Modus == 1) spiel.MausHoch(e.X, e.Y);
    }

    protected override void OnMouseWheel(MouseEventArgs e)
    {
        base.OnMouseWheel(e);
        spiel.Zoomen(e.X, Math.Max(Spiel.HUD, e.Y), e.Delta > 0 ? 1.15f : 1f / 1.15f);
    }

    void Knopf(string id, Rectangle r)
    {
        switch (id)
        {
            case "x": Close(); break;
            case "hilfe": spiel.Hilfe = !spiel.Hilfe; break;
            case "fahren": spiel.SetzeModus(0); break;
            case "bauen": spiel.SetzeModus(1); break;
            case "speichern": Speichern(false); break;
            case "strecken": StreckenMenue().Show(this, new Point(r.X, Spiel.HUD)); break;
        }
    }

    bool Verwerfen()
    {
        spiel.BeendeFahrschule();
        if (!spiel.Geaendert) return true;
        DialogResult r = MessageBox.Show(this, "Die aktuelle Strecke wurde ge\u00e4ndert. Vorher speichern?", "Mini Rider", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
        if (r == DialogResult.Cancel) return false;
        if (r == DialogResult.Yes) return Speichern(false);
        return true;
    }

    ContextMenuStrip StreckenMenue()
    {
        ContextMenuStrip m = new ContextMenuStrip();
        m.Items.Add(spiel.Fahrschule ? "Fahrschule beenden (F2)" : "Fahrschule \u2013 gef\u00fchrtes Tutorial (F2)", null, (s, e) =>
        {
            if (spiel.Fahrschule) spiel.BeendeFahrschule(); else spiel.StarteFahrschule();
        });
        m.Items.Add(new ToolStripSeparator());
        ToolStripMenuItem kopf = new ToolStripMenuItem("Eingebaute Strecken"); kopf.Enabled = false;
        m.Items.Add(kopf);
        for (int i = 0; i < Spiel.EingebauteNamen.Length; i++)
        {
            int nr = i;
            m.Items.Add("   " + Spiel.EingebauteNamen[i], null, (s, e) => { if (Verwerfen()) spiel.LadeStrecke(Spiel.Eingebaut(nr)); });
        }
        m.Items.Add(new ToolStripSeparator());
        ToolStripMenuItem kopf2 = new ToolStripMenuItem(spiel.TeamOrdner ? "Gespeicherte Strecken (gemeinsamer Ordner)" : "Gespeicherte Strecken (lokal)"); kopf2.Enabled = false;
        m.Items.Add(kopf2);
        try
        {
            List<FileInfo> dateien = new List<FileInfo>(new DirectoryInfo(spiel.Ordner).GetFiles("*.rider"));
            dateien.Sort((a, b) => b.LastWriteTimeUtc.CompareTo(a.LastWriteTimeUtc));
            int n = 0;
            foreach (FileInfo fi in dateien)
            {
                if (n++ >= 40) break;
                string name, autor;
                try { Strecke.Kopf(fi.FullName, out name, out autor); } catch { continue; }
                string pfad = fi.FullName;
                m.Items.Add("   " + name + (autor.Length > 0 ? "  (" + autor + ")" : ""), null, (s, e) =>
                {
                    if (!Verwerfen()) return;
                    try { spiel.LadeStrecke(Strecke.Laden(pfad)); }
                    catch (Exception ex) { MessageBox.Show(this, "Strecke konnte nicht geladen werden:\n" + ex.Message, "Mini Rider"); }
                });
            }
            if (n == 0) { ToolStripMenuItem leer = new ToolStripMenuItem("   (noch keine)"); leer.Enabled = false; m.Items.Add(leer); }
        }
        catch (Exception ex) { ToolStripMenuItem f = new ToolStripMenuItem("   Ordner nicht lesbar: " + ex.Message); f.Enabled = false; m.Items.Add(f); }
        m.Items.Add(new ToolStripSeparator());
        m.Items.Add("Neue leere Strecke", null, (s, e) =>
        {
            if (!Verwerfen()) return;
            spiel.LadeStrecke(Spiel.Leer());
            spiel.SetzeModus(1);
        });
        m.Items.Add("Ordner \u00f6ffnen", null, (s, e) => { try { Process.Start("explorer.exe", "\"" + spiel.Ordner + "\""); } catch { } });
        return m;
    }

    bool Speichern(bool schnell)
    {
        if (spiel.Fahrschule) { spiel.Melde("In der Fahrschule wird nichts gespeichert"); return false; }
        Strecke st = spiel.Strecke;
        string datei = st.Datei;
        if (!schnell || datei == null || st.Eingebaut)
        {
            string name = Eingabe("Strecke speichern", "Name der Strecke:", st.Eingebaut ? "" : st.Name);
            if (string.IsNullOrEmpty(name)) return false;
            datei = Path.Combine(spiel.Ordner, Spiel.Dateiname(name) + ".rider");
            if (File.Exists(datei) && !string.Equals(datei, st.Datei, StringComparison.OrdinalIgnoreCase))
            {
                string n, a;
                try { Strecke.Kopf(datei, out n, out a); } catch { a = ""; }
                if (MessageBox.Show(this, "Es gibt schon eine Strecke \"" + name + "\"" + (a.Length > 0 ? " von " + a : "") + ". \u00dcberschreiben?", "Mini Rider", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return false;
            }
            if (st.Eingebaut || string.IsNullOrEmpty(st.Autor)) st.Autor = spiel.Ich;
            st.Name = name;
        }
        try
        {
            Directory.CreateDirectory(spiel.Ordner);
            st.Speichern(datei);
            spiel.Geaendert = false;
            spiel.Melde("Gespeichert: " + st.Name + (spiel.TeamOrdner ? " (gemeinsamer Ordner)" : ""));
            return true;
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "Speichern fehlgeschlagen:\n" + ex.Message, "Mini Rider");
            return false;
        }
    }

    string Eingabe(string titel, string text, string vorgabe)
    {
        using (Form f = new Form())
        {
            f.Text = titel;
            f.FormBorderStyle = FormBorderStyle.FixedDialog;
            f.StartPosition = FormStartPosition.CenterParent;
            f.ClientSize = new Size(340, 104);
            f.MaximizeBox = false; f.MinimizeBox = false; f.ShowInTaskbar = false;
            Label l = new Label(); l.Text = text; l.SetBounds(12, 12, 316, 18);
            TextBox t = new TextBox(); t.Text = vorgabe; t.SetBounds(12, 34, 316, 22);
            Button ok = new Button(); ok.Text = "OK"; ok.DialogResult = DialogResult.OK; ok.SetBounds(172, 68, 75, 26);
            Button ab = new Button(); ab.Text = "Abbrechen"; ab.DialogResult = DialogResult.Cancel; ab.SetBounds(253, 68, 75, 26);
            f.Controls.Add(l); f.Controls.Add(t); f.Controls.Add(ok); f.Controls.Add(ab);
            f.AcceptButton = ok; f.CancelButton = ab;
            spiel.Gas = spiel.Bremse = spiel.Links = spiel.Rechts = false;
            return f.ShowDialog(this) == DialogResult.OK ? t.Text.Trim() : null;
        }
    }
}
'@

try {
    Add-Type -TypeDefinition $code -ReferencedAssemblies System.Windows.Forms, System.Drawing -IgnoreWarnings -ErrorAction Stop
    [System.Windows.Forms.Application]::EnableVisualStyles()
    [System.Windows.Forms.Application]::Run((New-Object RiderFenster -ArgumentList $status, $lokal, $meinName))
} catch {
    [System.Windows.Forms.MessageBox]::Show("Das Spiel konnte nicht gestartet werden:`n`n" + $_.Exception.Message, 'Mini Rider') | Out-Null
}
