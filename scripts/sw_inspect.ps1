# Аудит открытой детали; не сохраняет и не переключает конфигурацию.
param(
  [string]$Model,
  [string]$Out,
  [string]$InteropDir = 'C:\Program Files\SOLIDWORKS Corp\SOLIDWORKS\api\redist',
  [switch]$CompileOnly
)
$ErrorActionPreference = 'Stop'
$interop = Join-Path $InteropDir 'SolidWorks.Interop.sldworks.dll'
[void][Reflection.Assembly]::LoadFrom($interop)
Add-Type -ReferencedAssemblies $interop -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
using SolidWorks.Interop.sldworks;
public static class SWInspect {
  public class FaceInfo {
    public int Index; public string Surface; public double AreaMm2;
    public double[] Normal, RootMm, Axis, OriginMm; public double? RadiusMm;
  }
  public class BodyInfo {
    public int Index, Type, EdgeCount; public string Name; public bool SheetMetal;
    public double[] ApproxBoxMm; public List<FaceInfo> Faces = new List<FaceInfo>();
  }
  public class Report {
    public string Model, Configuration, Revision;
    public string BoxWarning = "GetBodyBox is approximate; never use it as a drawing dimension.";
    public string Coverage = "GetBodies2: solid and sheet bodies including hidden. Mesh/graphics-only data needs separate inspection.";
    public object ModelViewNames;
    public List<BodyInfo> Bodies = new List<BodyInfo>();
    public List<string> Warnings = new List<string>();
  }
  static double[] Slice(double[] a, int start, int count, double k) {
    var r = new double[count]; for (int i=0; i<count; i++) r[i]=a[start+i]*k; return r;
  }
  public static Report Run(string path) {
    var sw = (ISldWorks)Marshal.GetActiveObject("SldWorks.Application");
    var dm = (IModelDoc2)sw.GetOpenDocumentByName(path);
    if (dm == null || dm.GetType() != 1) throw new InvalidOperationException("Open the specified SLDPRT first.");
    var p = (IPartDoc)dm;
    var r = new Report(); r.Model=dm.GetPathName(); r.Revision=sw.RevisionNumber();
    r.Configuration=dm.ConfigurationManager.ActiveConfiguration.Name; r.ModelViewNames=dm.GetModelViewNames();
    foreach (int bt in new int[] {0,1}) {
      var bodies=(object[])p.GetBodies2(bt,false); if (bodies==null) continue;
      foreach (object bo in bodies) {
        var b=(IBody2)bo; var bi=new BodyInfo();
        bi.Index=r.Bodies.Count+1; bi.Name=b.Name; bi.Type=b.GetType(); bi.SheetMetal=b.IsSheetMetal();
        var box=(double[])b.GetBodyBox(); if (box!=null) bi.ApproxBoxMm=Slice(box,0,box.Length,1000);
        var edges=(object[])b.GetEdges(); bi.EdgeCount=edges==null?0:edges.Length;
        var faces=(object[])b.GetFaces();
        if(faces!=null) foreach(object fo in faces) {
          var f=(IFace2)fo; var fi=new FaceInfo(); fi.Index=bi.Faces.Count+1;
          try {
            fi.AreaMm2=f.GetArea()*1e6; var s=(ISurface)f.GetSurface();
            if (s.IsPlane()) {
              fi.Surface="plane"; var a=(double[])s.PlaneParams;
              fi.Normal=Slice(a,0,3,1); fi.RootMm=Slice(a,3,3,1000);
            } else if(s.IsCylinder()) {
              fi.Surface="cylinder"; var a=(double[])s.CylinderParams;
              fi.OriginMm=Slice(a,0,3,1000); fi.Axis=Slice(a,3,3,1); fi.RadiusMm=a[6]*1000;
            } else if(s.IsCone()) fi.Surface="cone";
            else if(s.IsSphere()) fi.Surface="sphere";
            else if(s.IsTorus()) fi.Surface="torus";
            else fi.Surface="other";
          } catch(Exception ex) {
            fi.Surface="unreadable"; r.Warnings.Add("body "+bi.Index+" face "+fi.Index+": "+ex.Message);
          }
          bi.Faces.Add(fi);
        }
        r.Bodies.Add(bi);
      }
    }
    if(r.Bodies.Count==0) r.Warnings.Add("No solid/sheet bodies returned. Check mesh, graphics, configuration and import.");
    return r;
  }
}
'@
if ($CompileOnly) { Write-Output 'Compile OK: SWInspect'; return }
if (-not $Model -or -not $Out) { throw 'Укажите -Model и -Out.' }
$modelPath = [IO.Path]::GetFullPath($Model)
$outPath = [IO.Path]::GetFullPath($Out)
if ([string]::Equals($modelPath, $outPath, [StringComparison]::OrdinalIgnoreCase)) {
  throw 'Выходной JSON не должен заменять исходную модель.'
}
if ([IO.Path]::GetExtension($outPath) -ne '.json') { throw 'Путь -Out должен иметь расширение .json.' }
$report = [SWInspect]::Run($modelPath)
$json = $report | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($outPath, $json, (New-Object Text.UTF8Encoding($false)))
Write-Output ("Report: {0}; bodies: {1}; warnings: {2}" -f $outPath, $report.Bodies.Count, $report.Warnings.Count)
