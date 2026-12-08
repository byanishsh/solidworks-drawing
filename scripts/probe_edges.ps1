# Пробник выбора: для точек модели (мм) печатает 3 ближайших ребра вида с расстоянием на листе (мм) и концами ребра (мм модели).
# Переменные окружения: PV_T — тип вида (0 — обычный, 2 — разрез, 3 — выносной), PV_L — метка разреза, PV_P — точки "x,y,z;x,y,z".
# PV_N — точное имя вида на текущем листе; имеет приоритет над PV_T/PV_L.
# Пример: $env:PV_T=2; $env:PV_L='А'; $env:PV_P='0,30,10;0,21,46.25'; & .\probe_edges.ps1 'C:\...\Деталь.SLDDRW'
param([string]$Drw, [string]$InteropDir = "C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist", [switch]$CompileOnly)
$ErrorActionPreference = "Stop"
$r = $InteropDir
[void][Reflection.Assembly]::LoadFrom("$r\SolidWorks.Interop.sldworks.dll")
Add-Type -ReferencedAssemblies "$r\SolidWorks.Interop.sldworks.dll" -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices; using SolidWorks.Interop.sldworks;
public static class PE {
  static ISldWorks sw;
  static double[] S(IView v, double[] m) {
    var mu = (IMathUtility)sw.GetMathUtility();
    return (double[])((IMathPoint)((IMathPoint)mu.CreatePoint(m)).MultiplyTransform((IMathTransform)v.ModelToViewTransform)).ArrayData;
  }
  static double SegD(double px, double py, double ax, double ay, double bx, double by) {
    double dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy; double t = l < 1e-20 ? 0 : Math.Max(0, Math.Min(1, ((px - ax) * dx + (py - ay) * dy) / l));
    double qx = ax + t * dx - px, qy = ay + t * dy - py; return Math.Sqrt(qx * qx + qy * qy);
  }
  public static string Run(string path) {
    var sb = new StringBuilder(); var t0 = DateTime.Now;
    sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    var dm = (IModelDoc2)sw.GetOpenDocumentByName(path); if(dm==null || dm.GetType()!=3) throw new InvalidOperationException("Drawing not open.");
    var dd = (IDrawingDoc)dm;
    IView v2=null; int matches=0;
    string typeValue=System.Environment.GetEnvironmentVariable("PV_T");
    int vt=String.IsNullOrEmpty(typeValue)?0:int.Parse(typeValue);
    string vl=System.Environment.GetEnvironmentVariable("PV_L");
    string viewName=System.Environment.GetEnvironmentVariable("PV_N");
    for(var v=(IView)((IView)dd.GetFirstView()).GetNextView();v!=null;v=(IView)v.GetNextView()) {
      bool ok=!String.IsNullOrEmpty(viewName)?v.GetName2()==viewName:
        (vt==0?v.Type!=2 && v.Type!=3:v.Type==vt) &&
        (String.IsNullOrEmpty(vl) || vt==0 || (vt==2?((IDrSection)v.GetSection()).GetLabel()==vl:vt==3 && ((IDetailCircle)v.GetDetail()).GetLabel()==vl));
      if(ok) { v2=v; matches++; }
    }
    if(matches!=1) throw new InvalidOperationException("Matched "+matches+" views; set PV_N to an exact view name on the current sheet.");
    var referenced=(IModelDoc2)v2.ReferencedDocument;
    if(referenced!=null && referenced.GetType()==2) throw new InvalidOperationException("This probe supports parts; assemblies require component transforms.");
    var ents = (object[])v2.GetVisibleEntities2(null, 1);
    sb.AppendLine("edges " + (ents == null ? -1 : ents.Length) + " t " + (DateTime.Now - t0).TotalSeconds.ToString("F1"));
    var sheet = new List<double[]>(); var desc = new List<string>();
    if(ents==null) throw new InvalidOperationException("No visible edges returned.");
    foreach (object o in ents) {
      var e = (IEdge)o; var cpd = (ICurveParamData)e.GetCurveParams3(); var c = (ICurve)e.GetCurve();
      var tess = (double[])c.GetTessPts(2e-4, 2e-4, (double[])cpd.StartPoint, (double[])cpd.EndPoint);
      var arr = new List<double>();
      if (tess != null) for (int i = 0; i + 2 < tess.Length; i += 3) { var q = S(v2, new double[]{ tess[i], tess[i+1], tess[i+2] }); arr.Add(q[0]); arr.Add(q[1]); }
      sheet.Add(arr.ToArray()); var a = (double[])cpd.StartPoint; var b = (double[])cpd.EndPoint;
      desc.Add(string.Format("line {6} {0:F2} {1:F2} {2:F2} -> {3:F2} {4:F2} {5:F2}", a[0]*1000, a[1]*1000, a[2]*1000, b[0]*1000, b[1]*1000, b[2]*1000, c.IsLine()));
    }
    sb.AppendLine("tess t " + (DateTime.Now - t0).TotalSeconds.ToString("F1"));
    string pointSpec=System.Environment.GetEnvironmentVariable("PV_P");
    if(String.IsNullOrEmpty(pointSpec)) throw new ArgumentException("Set PV_P: x,y,z;x,y,z in model mm.");
    var pl=new List<double[]>(); foreach(var tok in pointSpec.Split(';')) { var f=tok.Split(','); if(f.Length!=3) throw new ArgumentException("Each PV_P point needs x,y,z."); pl.Add(new double[]{ double.Parse(f[0], System.Globalization.CultureInfo.InvariantCulture), double.Parse(f[1], System.Globalization.CultureInfo.InvariantCulture), double.Parse(f[2], System.Globalization.CultureInfo.InvariantCulture) }); }
    var pts = pl.ToArray();
    foreach (var m in pts) {
      var tp = S(v2, new double[]{ m[0]/1000, m[1]/1000, m[2]/1000 });
      var ds = new List<KeyValuePair<double,string>>();
      for (int k = 0; k < sheet.Count; k++) { var q = sheet[k]; double d = 1e9;
        for (int i = 2; i + 1 < q.Length; i += 2) d = Math.Min(d, SegD(tp[0], tp[1], q[i-2], q[i-1], q[i], q[i+1]));
        ds.Add(new KeyValuePair<double,string>(d, desc[k])); }
      ds.Sort((p, q) => p.Key.CompareTo(q.Key));
      sb.AppendLine(string.Format("({0},{1},{2})", m[0], m[1], m[2]));
      for (int i = 0; i < 3 && i < ds.Count; i++) sb.AppendLine(string.Format("   {0:F2} {1}", ds[i].Key * 1000, ds[i].Value));
    }
    dm.ClearSelection2(true);
    sb.AppendLine("total t " + (DateTime.Now - t0).TotalSeconds.ToString("F1"));
    return sb.ToString();
  }
}
'@
if($CompileOnly) { Write-Output "Compile OK: PE"; return }
if(-not $Drw) { throw "Укажите -Drw." }
[PE]::Run([IO.Path]::GetFullPath($Drw))
