# Старт нового чертежа по явным параметрам плана. Дополнительные виды/разрезы добавляются по геометрии.
param(
  [string]$Model, [string]$Drawing, [string]$Template, [string]$SheetFormat,
  [string]$ViewName, [string]$Configuration,
  [int]$PaperSize = 8, [double]$WidthMm = 420, [double]$HeightMm = 297,
  [int]$ScaleNumerator = 1, [int]$ScaleDenominator = 1,
  [string]$InteropDir = 'C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist',
  [switch]$CompileOnly
)
$ErrorActionPreference = 'Stop'
$interop = Join-Path $InteropDir 'SolidWorks.Interop.sldworks.dll'
[void][Reflection.Assembly]::LoadFrom($interop)
Add-Type -ReferencedAssemblies $interop -TypeDefinition @'
using System; using System.IO; using System.Text; using System.Runtime.InteropServices;
using SolidWorks.Interop.sldworks;
public static class SWViews {
  public static StringBuilder Log = new StringBuilder();
  static void Check(bool ok, string message) { if(!ok) throw new InvalidOperationException(message); }
  public static string Run(string model,string drawing,string template,string format,string viewName,string configuration,int paper,double width,double height,int num,int den) {
    Log.Length=0;
    Check(File.Exists(model)&&File.Exists(template)&&File.Exists(format),"Model/template/sheet format not found.");
    Check(!File.Exists(drawing),"Choose a new output path; existing drawing will not be overwritten.");
    Check(width>0&&height>0&&num>0&&den>0,"Page size and scale must be positive.");
    Check(String.Equals(Path.GetExtension(drawing),".slddrw",StringComparison.OrdinalIgnoreCase),"Output extension must be SLDDRW.");
    var sw=(ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    Check(sw.GetOpenDocumentByName(drawing)==null,"Output document is already open.");
    var part=(IModelDoc2)sw.GetOpenDocumentByName(model);
    Check(part!=null && part.GetType()==1,"Open the specified part first.");
    Check(part.GetConfigurationByName(configuration)!=null,"Configuration not found.");
    var names=(string[])part.GetModelViewNames();
    Check(names!=null && Array.IndexOf(names,viewName)>=0,"Use an exact model view name from GetModelViewNames.");
    var dm=(IModelDoc2)sw.NewDocument(template,paper,width/1000,height/1000);
    Check(dm!=null,"NewDocument returned null.");
    var dd=(IDrawingDoc)dm; var sheet=(ISheet)dd.GetCurrentSheet(); var x=dm.Extension;
    Check(dd.SetupSheet6(sheet.GetName(),paper,12,num,den,true,format,width/1000,height/1000,"",false,0,0,0,0,1,1),"SetupSheet6 failed.");
    Check(sheet.SetScale(num,den,true,false),"SetScale failed.");
    Check(x.SetUserPreferenceInteger(13,0,6),"Cannot set drawing standard GOST.");
    Check(x.SetUserPreferenceInteger(542,0,2),"Cannot set section line style.");
    Check(x.SetUserPreferenceToggle(242,0,false),"Cannot set section label preference.");
    Check(x.SetUserPreferenceInteger(245,302,0),"Cannot set section label name.");
    Check(x.SetUserPreferenceToggle(189,0,false),"Cannot disable automatic center marks.");
    var v=dd.CreateDrawViewFromModelView3(model,viewName,width/2000,height*0.55/1000,0);
    Check(v!=null,"CreateDrawViewFromModelView3 returned null.");
    v.ReferencedConfiguration=configuration; v.UseSheetScale=1;
    dm.EditRebuild3();
    Check(v.ReferencedConfiguration==configuration,"View configuration mismatch.");
    Log.AppendLine("view "+v.GetName2()+"; configuration "+v.ReferencedConfiguration+"; scale "+v.ScaleDecimal);
    var outline=(double[])v.GetOutline();
    if(outline!=null) Log.AppendLine("outline_m "+String.Join(";",Array.ConvertAll(outline,z=>z.ToString("R",System.Globalization.CultureInfo.InvariantCulture))));
    int e=0,w=0; bool saved=x.SaveAs3(drawing,0,1,null,null,ref e,ref w);
    Log.AppendLine("save "+saved+" errors "+e+" warnings "+w);
    Check(saved && e==0 && File.Exists(drawing) && new FileInfo(drawing).Length>0,"Drawing save failed.");
    return Log.ToString();
  }
}
'@
if ($CompileOnly) { Write-Output 'Compile OK: SWViews'; return }
foreach ($required in @('Model','Drawing','Template','SheetFormat','ViewName','Configuration')) {
  if (-not (Get-Variable -Name $required -ValueOnly)) { throw ("Укажите -" + $required) }
}
try {
  [SWViews]::Run([IO.Path]::GetFullPath($Model), [IO.Path]::GetFullPath($Drawing),
    [IO.Path]::GetFullPath($Template), [IO.Path]::GetFullPath($SheetFormat),
    $ViewName, $Configuration, $PaperSize, $WidthMm, $HeightMm, $ScaleNumerator, $ScaleDenominator)
} catch { Write-Output ([SWViews]::Log.ToString()); throw }
