"""Собрать разовый скрипт-патч из скрипта размеров задачи (2_dims) или sw_template.ps1.

python patch_gen.py src.ps1 dst.ps1 body.txt [--class SWP] [--axis-vtx]

- копирует src, меняет имя класса (тип с тем же именем в новом процессе не мешает, но так патчи различимы в логах);
- если чертёж закрыт — открывает его OpenDoc6 (тихо), иначе работает с открытым;
- заменяет тело Run между "    IView v1=RequireView(" (или закомментированным) и "    Save(drw);" (или закомментированным) на body.txt; Save остаётся;
- --axis-vtx добавляет AxisVtx: размер от линии на оси детали до вершины (нужны SkLine, Sel, S, Val, DimType, Expect из 2_dims).
Проверка: powershell ... & dst.ps1 -CompileOnly. Патч не идемпотентен — запускать один раз.
"""
import re, sys, argparse

ap = argparse.ArgumentParser()
ap.add_argument("src"); ap.add_argument("dst"); ap.add_argument("body")
ap.add_argument("--class", dest="cls", default="SWP")
ap.add_argument("--axis-vtx", action="store_true")
a = ap.parse_args()

s = open(a.src, encoding="utf-8-sig").read().replace("﻿", "")
old = re.search(r"public static class (\w+)", s).group(1)
s = s.replace("public static class " + old, "public static class " + a.cls).replace("[" + old + "]", "[" + a.cls + "]")
s = s.replace('Compile OK: ' + old, 'Compile OK: ' + a.cls)

def rep(o, n):
    global s
    assert s.count(o) == 1, "marker not unique/absent: " + o
    s = s.replace(o, n)

rep("dm = (IModelDoc2)sw.GetOpenDocumentByName(drw);",
    'dm = (IModelDoc2)sw.GetOpenDocumentByName(drw); if(dm==null){ int oe=0,ow=0; dm=sw.OpenDoc6(drw,3,1,"",ref oe,ref ow); sb.AppendLine("open "+(dm!=null)+" e"+oe+" w"+ow); }')

if a.axis_vtx:
    helper = r'''  public static void AxisVtx(IView v, string tag, double[] a, double[] b, double[] e, double[] t, double expected) {
    bool inp=sw.GetUserPreferenceToggle(10);
    try {
      sw.SetUserPreferenceToggle(10,false);
      var seg=SkLine(v,a,b); dm.ClearSelection2(true);
      bool s1=seg.Select4(false,null); bool s2=Sel(v,"VERTEX",e,true); var p=S(v,t);
      var d=s1&&s2?(IDisplayDimension)dm.AddDimension2(p[0],p[1],0):null;
      sb.AppendLine(tag+" axis-vtx sel "+s1+"/"+s2+" dim "+Val(d,false)+" type "+DimType(d));
      Expect(d,tag,expected,0.02,false);
    } finally { try { dd.ActivateSheet(((ISheet)dd.GetCurrentSheet()).GetName()); } finally { sw.SetUserPreferenceToggle(10,inp); } }
  }
  public static string Run(string drw) {'''
    rep("  public static string Run(string drw) {", helper)

start = s.find("    IView v1=RequireView(")
if start < 0: start = s.index("    // IView v1=RequireView(")
end = s.find("    Save(drw);", start)
if end < 0:
    end = s.index("    // Save(drw);", start)
    s = s[:end] + "    Save(drw);" + s[end + len("    // Save(drw);"):]
body = open(a.body, encoding="utf-8-sig").read().rstrip() + "\n"
s = s[:start] + body + s[end:]
open(a.dst, "w", encoding="utf-8-sig").write(s)
print("ok", a.dst, "class", a.cls)
