# Закрывает в SW только документы, чей полный путь содержит Filter (свои результаты, например "v9").
# Остальные пропускает ("skip"). Несохранённый не закрывает ("DIRTY"), если не задан -Discard (только для своих файлов).
# Запуск: powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & .\sw_close.ps1 v9 [-Discard]"
param([string]$Filter, [switch]$Discard, [string]$InteropDir = "C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist", [switch]$CompileOnly)
[void][Reflection.Assembly]::LoadFrom("$InteropDir\SolidWorks.Interop.sldworks.dll")
Add-Type -ReferencedAssemblies "$InteropDir\SolidWorks.Interop.sldworks.dll" -TypeDefinition @'
using System; using System.Text; using System.Runtime.InteropServices; using SolidWorks.Interop.sldworks;
public static class CLS {
  public static string Run(string filter, bool discard) {
    if (string.IsNullOrEmpty(filter)) throw new ArgumentException("empty filter would match every document");
    var sb = new StringBuilder();
    var sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    object[] docs = (object[])sw.GetDocuments();
    if (docs == null) return "no docs";
    foreach (object o in docs) {
      var d = (IModelDoc2)o; string p = d.GetPathName();
      if (!p.Contains(filter)) { sb.AppendLine("skip " + p); continue; }
      if (d.GetSaveFlag() && !discard) { sb.AppendLine("DIRTY, not closed: " + p); continue; }
      sw.CloseDoc(d.GetTitle()); sb.AppendLine("closed " + p);
    }
    return sb.ToString();
  }
}
'@
if ($CompileOnly) { Write-Output "Compile OK: CLS"; return }
try { [CLS]::Run($Filter, [bool]$Discard) } catch { "ERROR: " + $_.Exception.Message }
