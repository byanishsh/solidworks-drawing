# Шаблон шага «размеры» для открытого чертежа SolidWorks. Скопируй рядом с чертежом, впиши свои вызовы в Run.
# Точки — в координатах модели, мм. Запуск в новом процессе (тип Add-Type не перекомпилируется в той же сессии):
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & .\x.ps1 'C:\...\Деталь.SLDDRW'" > out.txt
# Файл хранить в UTF-8 с одним BOM.
param([string]$Drw, [string]$InteropDir = "C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist", [switch]$CompileOnly)
$ErrorActionPreference = "Stop"
$r = $InteropDir
[void][Reflection.Assembly]::LoadFrom("$r\SolidWorks.Interop.sldworks.dll")
[void][Reflection.Assembly]::LoadFrom("$r\SolidWorks.Interop.swconst.dll")
Add-Type -ReferencedAssemblies "$r\SolidWorks.Interop.sldworks.dll", "$r\SolidWorks.Interop.swconst.dll" -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices; using SolidWorks.Interop.sldworks;
public static class SWD {
  public static StringBuilder sb = new StringBuilder(); public static ISldWorks sw; public static IModelDoc2 dm; public static IDrawingDoc dd;
  public static double[] P(double a, double b, double c) { return new double[] { a, b, c }; }
  // точка модели (мм) → лист (м)
  public static double[] S(IView v, double[] m) {
    var mu = (IMathUtility)sw.GetMathUtility();
    var p = (IMathPoint)mu.CreatePoint(new double[] { m[0] / 1000, m[1] / 1000, m[2] / 1000 });
    return (double[])((IMathPoint)p.MultiplyTransform((IMathTransform)v.ModelToViewTransform)).ArrayData;
  }
  static double[] SMeters(IView v, double[] m) { return S(v, new double[] { m[0] * 1000, m[1] * 1000, m[2] * 1000 }); }
  // сдвинуть вид так, чтобы точка модели m (мм) легла в точку листа (sx, sy), м
  public static void Place(IView v, double[] m, double sx, double sy) {
    var o = S(v, m); var p = (double[])v.Position; v.Position = new double[] { p[0] + sx - o[0], p[1] + sy - o[1] }; Invalidate();
  }
  // --- выбор по геометрии: кэш по листу, имени вида и преобразованию; Invalidate после перестроения
  class VE { public object[] ents; public double[] transform; public List<double[]> pts = new List<double[]>(); }
  static Dictionary<string, VE> cache = new Dictionary<string, VE>();
  static VE Ents(IView v) {
    string key=((ISheet)dd.GetCurrentSheet()).GetName()+"|"+v.GetName2();
    var transform=(double[])v.ModelToViewTransform.ArrayData;
    VE ve; bool same=cache.TryGetValue(key,out ve);
    if(same) {
      if(ve.transform.Length!=transform.Length) same=false;
      else for(int i=0;i<transform.Length;i++) if(ve.transform[i]!=transform[i]) { same=false; break; }
    }
    if(same) return ve;
    ve=new VE(); ve.transform=transform; ve.ents = (object[])v.GetVisibleEntities2(null, 1) ?? new object[0];
    foreach (object o in ve.ents) {
      var e = (IEdge)o; var cpd = (ICurveParamData)e.GetCurveParams3();
      var tess = (double[])((ICurve)e.GetCurve()).GetTessPts(2e-4, 2e-4, (double[])cpd.StartPoint, (double[])cpd.EndPoint);
      var a = new List<double>();
      if (tess != null) for (int i = 0; i + 2 < tess.Length; i += 3) { var q = SMeters(v, new double[] { tess[i], tess[i + 1], tess[i + 2] }); a.Add(q[0]); a.Add(q[1]); }
      ve.pts.Add(a.ToArray());
    }
    cache[key] = ve; return ve;
  }
  public static void Invalidate() { cache.Clear(); }
  static double SegD(double px, double py, double ax, double ay, double bx, double by) {
    double dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy; double t = l < 1e-20 ? 0 : Math.Max(0, Math.Min(1, ((px - ax) * dx + (py - ay) * dy) / l));
    double qx = ax + t * dx - px, qy = ay + t * dy - py; return Math.Sqrt(qx * qx + qy * qy);
  }
  // type: "EDGE" или "VERTEX"; m — точка модели, мм (для ребра — его середина, подальше от соседних)
  public static bool Sel(IView v, string type, double[] m, bool append) {
    if(v==null) throw new ArgumentNullException("v");
    if(type!="EDGE" && type!="VERTEX") throw new ArgumentException("Expected EDGE or VERTEX.");
    var referenced=(IModelDoc2)v.ReferencedDocument;
    if(referenced!=null && referenced.GetType()==2) throw new InvalidOperationException("Assemblies require component transforms; this helper supports parts.");
    var tp = S(v, m); var ve = Ents(v); double best = 1e9; object be = null;
    for (int k = 0; k < ve.ents.Length; k++) {
      var e = (IEdge)ve.ents[k];
      if (type == "VERTEX") {
        foreach (object vo in new object[] { e.GetStartVertex(), e.GetEndVertex() }) {
          if (vo == null) continue; var q = SMeters(v, (double[])((IVertex)vo).GetPoint());
          double d = Math.Sqrt((q[0] - tp[0]) * (q[0] - tp[0]) + (q[1] - tp[1]) * (q[1] - tp[1])); if (d < best) { best = d; be = vo; }
        }
      } else {
        var q = ve.pts[k]; for (int i = 2; i + 1 < q.Length; i += 2) { double d = SegD(tp[0], tp[1], q[i - 2], q[i - 1], q[i], q[i + 1]); if (d < best) { best = d; be = e; } }
      }
    }
    if (be == null || best > SelectionToleranceMm / 1000) { sb.AppendLine("  нет " + type + " у (" + m[0] + "; " + m[1] + "; " + m[2] + ") " + (best * 1000).ToString("F2") + " мм листа"); return false; }
    return v.SelectEntity(be, append);
  }
  public static double SelectionToleranceMm=1.5; // расстояние на листе, не точность модели
  // тип размера — IDisplayDimension.Type2 (swDimensionType_e); IDimension.GetType() в SW 2026 даёт 0 у всех размеров
  public static string DimType(IDisplayDimension d) { return d==null?"-":d.Type2.ToString(); }
  public static string Val(IDisplayDimension d, bool ang) {
    if (d == null) return "-"; double x = ((IDimension)d.GetDimension2(0)).GetSystemValue2("");
    return ang ? (x * 180 / Math.PI).ToString("F2") + "°" : (x * 1000).ToString("F2");
  }
  // размер между ребром a и элементом b (tb = EDGE/VERTEX); t — точка текста (для угла — ВНУТРИ угла); pre — префикс, напр. "<MOD-DIAM>"
  public static void Expect(IDisplayDimension d,string tag,double expected,double tolerance,bool angular) {
    if(d==null || tolerance<0) throw new InvalidOperationException(tag+": missing dimension or invalid tolerance.");
    var dimension=(IDimension)d.GetDimension2(0); int kind=d.Type2;
    bool actualAngular=kind==3 || kind==16;
    if(actualAngular!=angular) throw new InvalidOperationException(tag+": angular/linear type mismatch: "+kind);
    double actual=dimension.GetSystemValue2("")*(angular?180/Math.PI:1000);
    bool ok=!Double.IsNaN(actual) && Math.Abs(actual-expected)<=tolerance;
    sb.AppendLine(tag+" actual "+actual+" expected "+expected+" tolerance "+tolerance+" type "+kind+" OK "+ok);
    if(!ok) throw new InvalidOperationException(tag+": dimension value mismatch.");
  }
  public static void ExpectType(IDisplayDimension d,string tag,int expectedType) {
    if(d==null || d.Type2!=expectedType) throw new InvalidOperationException(tag+": expected type "+expectedType+", actual "+DimType(d));
  }
  public static IDisplayDimension Dim(IView v, string tag, double[] a, string tb, double[] b, double[] t, string pre, bool ang) {
    dm.ClearSelection2(true);
    bool s1 = Sel(v, "EDGE", a, false), s2 = Sel(v, tb, b, true); var p = S(v, t);
    var d = s1 && s2 ? (IDisplayDimension)dm.AddDimension2(p[0], p[1], 0) : null;
    if (d != null && pre != null) d.SetText(1, pre);
    sb.AppendLine(tag + " sel " + s1 + "/" + s2 + " dim " + Val(d, ang) + " type " + DimType(d));
    if(d==null) throw new InvalidOperationException(tag+": dimension failed.");
    int actualType=d.Type2;
    if(ang!=(actualType==3 || actualType==16)) throw new InvalidOperationException(tag+": angular/linear type mismatch."); return d;
  }
  // по одному ребру: kind 0 — длина прямого ребра, 1 — диаметр дуги, 2 — радиус
  public static IDisplayDimension One(IView v, string tag, double[] a, double[] t, int kind, string pre) {
    if(kind<0 || kind>2) throw new ArgumentOutOfRangeException("kind");
    dm.ClearSelection2(true); bool s1 = Sel(v, "EDGE", a, false); var p = S(v, t);
    var d = !s1 ? null : (IDisplayDimension)(kind == 0 ? dm.AddDimension2(p[0], p[1], 0) : kind == 1 ? dm.AddDiameterDimension2(p[0], p[1], 0) : dm.AddRadialDimension2(p[0], p[1], 0));
    if (d != null && pre != null) d.SetText(1, pre);
    sb.AppendLine(tag + " sel " + s1 + " dim " + Val(d, false) + " type " + DimType(d));
    if(d==null) throw new InvalidOperationException(tag+": dimension failed.");
    if(kind==1) ExpectType(d,tag,6); else if(kind==2) ExpectType(d,tag,5); return d;
  }
  // фаска: ребро фаски c и соседнее ребро a
  public static void Chamfer(IView v, string tag, double[] c, double[] a, double[] t) {
    dm.ClearSelection2(true); bool s1 = Sel(v, "EDGE", c, false), s2 = Sel(v, "EDGE", a, true); var p = S(v, t);
    var d = s1 && s2 ? (IDisplayDimension)dd.AddChamferDim(p[0], p[1], 0) : null; string val = "-";
    if (d != null) { double L = 0, A = 0; ((IDimension)d.GetDimension2(0)).GetSystemChamferValues(ref L, ref A); val = (L * 1000).ToString("F2") + " x " + (A * 180 / Math.PI).ToString("F1") + "°"; }
    sb.AppendLine(tag + " sel " + s1 + "/" + s2 + " chamfer " + val);
    if(d==null) throw new InvalidOperationException(tag+": chamfer failed.");
  }
  public static void Mark(IView v, string tag, double[] m) {
    dm.ClearSelection2(true); bool s = Sel(v, "EDGE", m, false);
    var c = s ? dd.InsertCenterMark3(2, false, false) : null; sb.AppendLine(tag + " sel " + s + " mark " + (c != null));
    if(c==null) throw new InvalidOperationException(tag+": center mark failed.");
  }
  // осевая между двумя рёбрами (размер от неё не ставить — SW мерит от её конца)
  public static void CenterLine(IView v, string tag, double[] a, double[] b) {
    dm.ClearSelection2(true); bool s1 = Sel(v, "EDGE", a, false), s2 = Sel(v, "EDGE", b, true);
    bool ok=s1 && s2 && dd.InsertCenterLine2()!=null; sb.AppendLine(tag+" осевая "+ok);
    if(!ok) throw new InvalidOperationException(tag+": center line failed.");
  }
  // подписи вида (А-А, Б-Б, В (5:1)) — в точку модели m
  public static void Label(IView v, double[] m) {
    var ns=(object[])v.GetNotes();
    if(ns==null || ns.Length!=1) throw new InvalidOperationException("Label is ambiguous; use MoveNote for an explicit INote.");
    MoveNote(v,(INote)ns[0],m);
  }
  public static void MoveNote(IView v,INote note,double[] m) {
    var c=S(v,m); bool ok=((IAnnotation)note.GetAnnotation()).SetPosition2(c[0],c[1],0);
    sb.AppendLine("note "+v.GetName2()+" "+ok); if(!ok) throw new InvalidOperationException("Cannot move note.");
  }
  // осевая окружность в эскизе вида (центр c, точка на окружности q — модель, мм) и её диаметр; k — масштаб листа
  public static void SketchCircleDia(IView v, string tag, double[] c, double[] q, double[] t, double k) {
    if(k<=0) throw new ArgumentOutOfRangeException("k");
    bool inp=sw.GetUserPreferenceToggle(10);
    try {
      sw.SetUserPreferenceToggle(10,false);
      if(!dd.ActivateView(v.GetName2())) throw new InvalidOperationException("Cannot activate view.");
      dm.ClearSelection2(true);
      var pos=(double[])v.Position; var cs=S(v,c); var qs=S(v,q);
      var seg=(ISketchSegment)dm.SketchManager.CreateCircle((cs[0]-pos[0])/k,(cs[1]-pos[1])/k,0,(qs[0]-pos[0])/k,(qs[1]-pos[1])/k,0);
      IDisplayDimension d=null;
      if(seg!=null) {
        seg.Style=4; dm.ClearSelection2(true);
        if(!seg.Select4(false,null)) throw new InvalidOperationException(tag+": sketch selection failed.");
        var p=S(v,t); d=(IDisplayDimension)dm.AddDiameterDimension2(p[0],p[1],0);
      }
      sb.AppendLine(tag+" circle "+(seg!=null)+" dim "+Val(d,false));
      ExpectType(d,tag,6);
    } finally {
      try { dd.ActivateSheet(((ISheet)dd.GetCurrentSheet()).GetName()); }
      finally { sw.SetUserPreferenceToggle(10,inp); }
    }
  }
  // вид по типу и метке: единственное совпадение на текущем листе; иначе RequireView
  public static IView RequireView(string name) {
    IView found=null;
    for(var v=(IView)((IView)dd.GetFirstView()).GetNextView();v!=null;v=(IView)v.GetNextView())
      if(v.GetName2()==name) { if(found!=null) throw new InvalidOperationException("Duplicate view name."); found=v; }
    if(found==null) throw new InvalidOperationException("View not found on current sheet: "+name);
    return found;
  }
  public static IView FindView(int type,string label) {
    var matches=new List<IView>();
    for(var v=(IView)((IView)dd.GetFirstView()).GetNextView();v!=null;v=(IView)v.GetNextView()) {
      if(type==0) { if(v.Type!=2 && v.Type!=3) matches.Add(v); continue; }
      if(v.Type!=type) continue;
      if(type==2 && label!=null && ((IDrSection)v.GetSection()).GetLabel()!=label) continue;
      if(type==3 && label!=null && ((IDetailCircle)v.GetDetail()).GetLabel()!=label) continue;
      matches.Add(v);
    }
    if(matches.Count!=1) throw new InvalidOperationException("View selection matched "+matches.Count+" views; use RequireView(name).");
    return matches[0];
  }
  public static void Save(string drw) {
    dm.ClearSelection2(true); dm.EditRebuild3();
    bool previous=sw.GetUserPreferenceToggle(323);
    try {
      sw.SetUserPreferenceToggle(323,false);
      int e=0,w=0; var x=dm.Extension;
      bool s1=x.SaveAs3(drw,0,1,null,null,ref e,ref w);
      sb.AppendLine("save "+s1+" errors "+e+" warnings "+w);
      if(!s1 || e!=0 || !File.Exists(drw) || new FileInfo(drw).Length==0) throw new IOException("SLDDRW save failed.");
      var pdf=(IExportPdfData)sw.GetExportFileData(1);
      if(pdf==null) throw new IOException("No PDF export data.");
      sb.AppendLine("pdf sheets "+pdf.SetSheets(1,null)); // в SW 2026 возвращает False, PDF при этом пишется
      e=0; w=0; string pdfPath=Path.ChangeExtension(drw,".pdf");
      bool s2=x.SaveAs3(pdfPath,0,1,pdf,null,ref e,ref w);
      sb.AppendLine("pdf "+s2+" errors "+e+" warnings "+w);
      if(!s2 || e!=0 || !File.Exists(pdfPath) || new FileInfo(pdfPath).Length==0) throw new IOException("PDF save failed.");
    } finally { sw.SetUserPreferenceToggle(323,previous); }
  }
  public static string Run(string drw) {
    sb.Length=0; Invalidate();
    sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    dm = (IModelDoc2)sw.GetOpenDocumentByName(drw); if(dm==null || dm.GetType()!=3) throw new InvalidOperationException("Drawing not open: "+drw);
    dd = (IDrawingDoc)dm; int e = 0; var active=(IModelDoc2)sw.ActivateDoc3(dm.GetTitle(),false,0,ref e);
    if(active==null || !String.Equals(active.GetPathName(),dm.GetPathName(),StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("Cannot activate drawing: "+e);
    sb.AppendLine("trailing0 " + dm.Extension.SetUserPreferenceInteger(15, 0, 2)); // ГОСТ: без незначащих нулей
    // IView v1=RequireView("Чертежный вид1"); // имя из этапа видов
    // Для нескольких листов сначала dd.ActivateSheet(имя), затем Invalidate().
    // --- свои вызовы, пример:
    // One(v1, "Ø70", P(-24.75, -24.75, 67), P(-50, 45, 67), 1, null);
    // Dim(v2, "22", P(0, 30, 10), "EDGE", P(0, 30, 32), P(0, 45, 21), null, false);
    // Expect(dimension,"tag",expectedMm,measurementToleranceMm,false);
    // ExpectType(dimension,"tag",6); // swDiameterDimension, проверить enum в swconst
    // Save(drw); // после проверки всех запланированных размеров
    return sb.ToString();
  }
}
'@
if($CompileOnly) { Write-Output "Compile OK: SWD"; return }
if(-not $Drw) { throw "Укажите -Drw." }
try { [SWD]::Run([IO.Path]::GetFullPath($Drw)) } catch { Write-Output ([SWD]::sb.ToString()); throw }
