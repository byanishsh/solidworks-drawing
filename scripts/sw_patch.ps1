# Правка по месту без пересборки: список аннотаций чертежа и перенос выбранных, затем SLDDRW + PDF.
# Список:  powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & .\sw_patch.ps1 'C:\...\x.SLDDRW' -List"
# Перенос: ... & .\sw_patch.ps1 'C:\...\x.SLDDRW' -Move 'Вид/Имя=x,y; t:57,15=x,y'
#   Ключ — "вид/имя" из списка (точно) или "t:текст" (текст аннотации целиком, должен быть один на листе).
#   x, y — мм на листе (от левого нижнего угла), как в списке; точка — положение текста (GetPosition).
#   PDF-координаты pdf_overlap.py: x_мм = pt*25.4/72, y_мм = высота_листа_мм - pt*25.4/72 (печатает сам).
# Чертёж не открыт — откроется тихо и закроется после сохранения. Открытый — останется открытым.
# -NoSave — только перенести (проверка). Объекты не создаёт и не удаляет: повтор безопасен.
param([string]$Drw, [switch]$List, [string]$Move = "", [switch]$NoSave,
      [string]$InteropDir = "C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist", [switch]$CompileOnly)
[void][Reflection.Assembly]::LoadFrom("$InteropDir\SolidWorks.Interop.sldworks.dll")
Add-Type -ReferencedAssemblies "$InteropDir\SolidWorks.Interop.sldworks.dll" -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Collections.Generic; using System.Globalization;
using System.Runtime.InteropServices; using SolidWorks.Interop.sldworks;
public static class SWP {
  public static StringBuilder sb = new StringBuilder();
  class Item { public string Key; public string Text; public IAnnotation A; }
  static string TextOf(IAnnotation a) {
    object o = a.GetSpecificAnnotation(); int t = a.GetType();
    try {
      if (o == null) return "type " + t + " (no specific annotation)";
      if (o is INote) return ((INote)o).GetText();
      if (o is IDisplayDimension) {
        var d = (IDisplayDimension)o; var dim = (IDimension)d.GetDimension2(0);
        string v = dim == null ? "?" : (dim.GetSystemValue2("") * (d.Type2 == 3 /*angular*/ ? 180 / Math.PI : 1000)).ToString("0.###", CultureInfo.GetCultureInfo("ru-RU"));
        return (d.GetText(1) + " " + v).Trim();
      }
      if (o is ISFSymbol) return "Ra: " + ((ISFSymbol)o).GetText(2);
    } catch (Exception ex) { return "type " + t + " text? " + ex.Message; }
    return "type " + t;
  }
  static List<Item> Collect(IDrawingDoc dd) {
    var r = new List<Item>(); var v = (IView)dd.GetFirstView();
    while (v != null) {
      var anns = (object[])v.GetAnnotations();
      if (anns != null) foreach (object o in anns) {
        try { var a = (IAnnotation)o; r.Add(new Item { Key = v.GetName2() + "/" + a.GetName(), Text = TextOf(a), A = a }); }
        catch (Exception ex) { sb.AppendLine("skip annotation in " + v.GetName2() + ": " + ex.Message); }
      }
      v = (IView)v.GetNextView();
    }
    return r;
  }
  static string Mm(IAnnotation a) { var p = a.GetPosition() as double[]; if (p == null || p.Length < 2) return "no position"; return (p[0] * 1000).ToString("F1", CultureInfo.InvariantCulture) + "," + (p[1] * 1000).ToString("F1", CultureInfo.InvariantCulture); }
  public static string Run(string drw, bool list, string move, bool nosave) {
    int e = 0, w = 0;
    var sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    var dm = (IModelDoc2)sw.GetOpenDocumentByName(drw); bool opened = false;
    if (dm == null) { dm = sw.OpenDoc6(drw, 3, 1, "", ref e, ref w); opened = dm != null; sb.AppendLine("open " + opened + " e" + e + " w" + w); if (dm == null) throw new InvalidOperationException("cannot open " + drw); }
    try {
      sw.ActivateDoc3(dm.GetTitle(), false, 0, ref e);
      var dd = (IDrawingDoc)dm; var items = Collect(dd);
      if (list) foreach (var it in items) sb.AppendLine(it.Key + " | " + it.Text.Replace("\r", " ").Replace("\n", " ") + " | " + Mm(it.A));
      int moved = 0, bad = 0;
      foreach (string part in move.Split(';')) {
        string s = part.Trim(); if (s.Length == 0) continue;
        int eq = s.LastIndexOf('='); if (eq < 0) { sb.AppendLine("BAD '" + s + "': need key=x,y"); bad++; continue; }
        string key = s.Substring(0, eq).Trim(); string[] xy = s.Substring(eq + 1).Split(',');
        double x, y;
        if (xy.Length != 2 || !double.TryParse(xy[0], NumberStyles.Float, CultureInfo.InvariantCulture, out x) || !double.TryParse(xy[1], NumberStyles.Float, CultureInfo.InvariantCulture, out y)) { sb.AppendLine("BAD '" + s + "': x,y in mm with dot"); bad++; continue; }
        var hit = items.FindAll(it => key.StartsWith("t:") ? it.Text == key.Substring(2) : it.Key == key);
        if (hit.Count != 1) { sb.AppendLine("BAD '" + key + "': found " + hit.Count + (hit.Count > 1 ? " (use view/name from -List)" : "")); bad++; continue; }
        string was = Mm(hit[0].A); bool ok = hit[0].A.SetPosition2(x / 1000, y / 1000, 0);
        sb.AppendLine("move " + hit[0].Key + " '" + hit[0].Text + "' " + was + " -> " + Mm(hit[0].A) + " " + ok); if (ok) moved++; else bad++;
      }
      if (move.Trim().Length > 0) sb.AppendLine("moved " + moved + " bad " + bad);
      if (moved > 0 && !nosave) {
        dm.ClearSelection2(true); dm.ForceRebuild3(false);
        bool prev = sw.GetUserPreferenceToggle(323);
        try {
          sw.SetUserPreferenceToggle(323, false); var x2 = dm.Extension;
          sb.AppendLine("save " + x2.SaveAs3(drw, 0, 1, null, null, ref e, ref w) + " e" + e + " w" + w);
          sb.AppendLine("pdf " + x2.SaveAs3(Path.ChangeExtension(drw, ".pdf"), 0, 1, (IExportPdfData)sw.GetExportFileData(1), null, ref e, ref w) + " e" + e + " w" + w);
        } finally { sw.SetUserPreferenceToggle(323, prev); }
      }
    } finally {
      if (opened) { if (dm.GetSaveFlag()) sb.AppendLine("left open: unsaved changes"); else { sw.CloseDoc(dm.GetTitle()); sb.AppendLine("closed"); } }
    }
    return sb.ToString();
  }
}
'@
if ($CompileOnly) { Write-Output "Compile OK: SWP"; return }
try { [SWP]::Run([IO.Path]::GetFullPath($Drw), [bool]$List, $Move, [bool]$NoSave) } catch { [SWP]::sb.ToString(); "ERROR: " + $_.Exception.Message; if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } }
