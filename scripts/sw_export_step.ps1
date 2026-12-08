# SLDPRT -> STEP AP214 copy (the part file is not changed), then re-import STEP and compare body.
# Run: powershell -ExecutionPolicy Bypass -File sw_export_step.ps1 <part.SLDPRT> <out.step>
param([string]$Part, [string]$Out)
$r = "C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist"
[void][Reflection.Assembly]::LoadFrom("$r\SolidWorks.Interop.sldworks.dll")
[void][Reflection.Assembly]::LoadFrom("$r\SolidWorks.Interop.swconst.dll")
Add-Type -ReferencedAssemblies "$r\SolidWorks.Interop.sldworks.dll", "$r\SolidWorks.Interop.swconst.dll" -TypeDefinition @'
using System; using System.Runtime.InteropServices; using SolidWorks.Interop.sldworks; using SolidWorks.Interop.swconst;
public static class SwExp {
  static string Body(IModelDoc2 d) {
    var bodies = (object[])((IPartDoc)d).GetBodies2((int)swBodyType_e.swSolidBody, true);
    if (bodies == null) return "solids 0";
    string s = "solids " + bodies.Length;
    foreach (IBody2 b in bodies) {
      var bx = (double[])b.GetBodyBox();
      var mp = (double[])b.GetMassProperties(1.0);
      s += string.Format("; faces {0}; box {1:F3} x {2:F3} x {3:F3} mm; volume {4:F1} mm3", b.GetFaceCount(),
        (bx[3]-bx[0])*1000, (bx[4]-bx[1])*1000, (bx[5]-bx[2])*1000, mp[3]*1e9);
      var h = new System.Collections.Generic.SortedDictionary<int,int>();
      foreach (IFace2 f in (object[])b.GetFaces()) { int t = ((ISurface)f.GetSurface()).Identity(); h[t] = h.ContainsKey(t) ? h[t] + 1 : 1; }
      s += "; types"; foreach (var kv in h) s += " " + kv.Key + ":" + kv.Value;
    }
    return s;
  }
  // Close leftover unsaved imports (empty path) - imported STEP gets the same title as the part.
  static string CloseImports(ISldWorks sw) {
    string s = "";
    var docs = (object[])sw.GetDocuments();
    if (docs != null) foreach (IModelDoc2 x in docs) if (x.GetPathName() == "") { s += "quit import " + x.GetTitle() + "\n"; sw.QuitDoc(x.GetTitle()); }
    return s;
  }
  public static string Run(string part, string outp) {
    var sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    int e = 0, w = 0;
    string pre = CloseImports(sw);
    var d = (IModelDoc2)sw.GetOpenDocumentByName(part);
    bool opened = false;
    if (d == null) { d = (IModelDoc2)sw.OpenDoc6(part, 1, 1 | 2 /*Silent|ReadOnly*/, "", ref e, ref w); opened = true; }
    if (d == null) return "open failed " + e;
    string res = "SRC " + Body(d) + "\n";
    sw.SetUserPreferenceIntegerValue((int)swUserPreferenceIntegerValue_e.swStepAP, 214);
    bool ok = d.Extension.SaveAs3(outp, 0, 1 | 2 /*Silent|Copy*/, null, null, ref e, ref w);
    res += "save " + ok + " err " + e + " warn " + w + "\n";
    if (opened) sw.CloseDoc(d.GetTitle());
    var imp = sw.GetImportFileData(outp);
    var s = (IModelDoc2)sw.LoadFile4(outp, "r", imp, ref e);
    if (s == null) return res + "reimport failed " + e;
    res += "STEP " + Body(s) + "\n";
    res += CloseImports(sw) + "docs left " + sw.GetDocumentCount();
    return pre + res;
  }
}
'@
[SwExp]::Run($Part, $Out)
